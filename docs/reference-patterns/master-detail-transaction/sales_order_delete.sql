CREATE OR ALTER FUNCTION dbo.fn_getSalesOrderDeleteLines (@so_id int, @sd_id int)
RETURNS TABLE
AS
RETURN
(
    SELECT
        d.sd_id,
        ISNULL(d.sd_serial_no, '') AS sd_serial_no,
        so.so_id,
        ISNULL(so.so_posted_yn, 'N') AS posted,
        so.so_invoice_date,
        m.mh_id,
        CASE WHEN ISNULL(so.so_posted_yn, 'N') = 'Y' THEN dbo.fn_isLatestMovement(d.sd_serial_no, m.mh_id) ELSE 'N' END AS latest,
        dbo.fn_getNextMovementText(d.sd_serial_no, m.mh_id) AS next_text,
        CASE WHEN EXISTS (SELECT 1 FROM SalesReturns sr WHERE sr.sr_so_id = so.so_id AND sr.sr_serial_no = d.sd_serial_no)
             THEN 'Y' ELSE 'N' END AS has_return,
        CASE WHEN EXISTS (SELECT 1 FROM WarrantyClaims w WHERE w.wcl_serial_no = d.sd_serial_no AND w.wcl_so_order_no = so.so_id)
             THEN 'Y' ELSE 'N' END AS has_warranty,
        CASE WHEN ISNULL(so.so_posted_yn, 'N') = 'Y'
              AND EXISTS (SELECT 1 FROM AdapterMovements am WHERE am.am_ref_id = d.sd_id AND am.am_serial_no = d.sd_serial_no AND am.am_qty > 0)
             THEN 'Y' ELSE 'N' END AS has_adapter
    FROM SalesOrderDetails d
    JOIN SalesOrders so ON so.so_id = d.sd_order_no
    CROSS APPLY (
        SELECT CASE WHEN ISNULL(so.so_posted_yn, 'N') = 'Y'
                    THEN dbo.fn_getMovementId(d.sd_serial_no, 4, ISNULL(so.so_posted_date, so.so_cre_date))
                    ELSE dbo.fn_getMovementId(d.sd_serial_no, 3, d.sd_cre_date)
               END AS mh_id
    ) m
    WHERE (@sd_id > 0 AND d.sd_id = @sd_id)
       OR (@sd_id = 0 AND d.sd_order_no = @so_id)
)
GO

CREATE OR ALTER PROC backupAndDeleteSalesOrderDetail
    @sd_id int,
    @user int,
    @reason nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @serial_no nvarchar(255), @so_id int, @posted char(1), @mh_id int, @latest char(1);
    DECLARE @deleted_status int, @sdh_id int, @am_id int, @adapter_id int, @amdh_id int;

    SELECT @serial_no = sd_serial_no, @so_id = so_id, @posted = posted, @mh_id = mh_id, @latest = latest
    FROM dbo.fn_getSalesOrderDeleteLines(0, @sd_id);

    IF @so_id IS NULL
        RETURN;

    SELECT @deleted_status = s_id FROM status WHERE s_name = 'Sale Deleted';

    INSERT INTO SalesDeleteHistory
    (sdh_sale_type, sdh_delete_type, sdh_ref_id, sdh_so_id, sdh_serial_no, sdh_invoice_no, sdh_invoice_date,
     sdh_customer, sdh_price, sdh_mh_id, sdh_stock_updated_yn, sdh_data, sdh_reason, sdh_cre_by, sdh_cre_date)
    SELECT
        'Sales Order',
        CASE WHEN @posted = 'N' THEN 'Unposted' WHEN @latest = 'Y' THEN 'Recent' ELSE 'Old' END,
        d.sd_id, so.so_id, d.sd_serial_no, d.sd_invoice_no, so.so_invoice_date,
        c.c_name, d.sd_price, @mh_id, @latest,
        (SELECT
            (SELECT * FROM SalesOrderDetails x WHERE x.sd_id = @sd_id FOR JSON PATH, INCLUDE_NULL_VALUES) AS SalesOrderDetails,
            (SELECT * FROM SalesOrders x WHERE x.so_id = @so_id FOR JSON PATH, INCLUDE_NULL_VALUES) AS SalesOrders,
            (SELECT * FROM MovementHistory x WHERE x.mh_id = @mh_id FOR JSON PATH, INCLUDE_NULL_VALUES) AS MovementHistory,
            (SELECT * FROM SerialNumbers x WHERE x.sn_serial_no = @serial_no FOR JSON PATH, INCLUDE_NULL_VALUES) AS SerialNumbers
         FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
        @reason, @user, dbo.GetGulfTime()
    FROM SalesOrderDetails d
    JOIN SalesOrders so ON so.so_id = d.sd_order_no
    LEFT JOIN Customers c ON c.c_id = so.so_customer
    WHERE d.sd_id = @sd_id;

    SET @sdh_id = SCOPE_IDENTITY();

    UPDATE MovementHistory SET mh_status = @deleted_status WHERE mh_id = @mh_id;

    IF @latest = 'Y'
        UPDATE SerialNumbers
        SET sn_sold_yn = NULL, sn_so_id = NULL, sn_sold_by = NULL, sn_sold_on = NULL, sn_price = 0
        WHERE sn_serial_no = @serial_no;

    IF @posted = 'Y'
    BEGIN
        SELECT TOP 1 @am_id = am_id
        FROM AdapterMovements
        WHERE am_ref_id = @sd_id AND am_serial_no = @serial_no AND am_qty > 0
        ORDER BY am_id;

        IF @am_id IS NOT NULL
        BEGIN
            EXEC deleteAdapterMovementWithBackup @am_id, 'Sale', @sdh_id, @user, @adapter_id OUTPUT, @amdh_id OUTPUT;

            UPDATE SalesDeleteHistory
            SET sdh_adapter_id = @adapter_id, sdh_amdh_id = @amdh_id
            WHERE sdh_id = @sdh_id;
        END
    END

    DELETE FROM SalesOrderDetails WHERE sd_id = @sd_id;
END
GO

CREATE OR ALTER PROC updateSalesOrderTotals
    @so_id int
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @qty int, @amount decimal(18,2), @vat_type varchar(35);

    IF NOT EXISTS (SELECT 1 FROM SalesOrderDetails WHERE sd_order_no = @so_id)
    BEGIN
        DELETE FROM SalesOrders WHERE so_id = @so_id;
        RETURN;
    END

    SELECT @qty = COUNT(*), @amount = SUM(ISNULL(sd_price, 0))
    FROM SalesOrderDetails
    WHERE sd_order_no = @so_id;

    SELECT @vat_type = so_vat_amt_type FROM SalesOrders WHERE so_id = @so_id;

    UPDATE so
    SET so_qty = @qty,
        so_sales_price = v.SalesPriceExVat,
        so_vat_amt = v.VatAmount,
        so_total_price = v.TotalPrice
    FROM SalesOrders so
    CROSS APPLY dbo.CalculateVat(@vat_type, @amount, 5) v
    WHERE so.so_id = @so_id;
END
GO

CREATE OR ALTER PROC backupAndDeleteSalesOrder
    @so_id int,
    @user int,
    @reason nvarchar(500),
    @message varchar(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @sd_id int = 0, @next_id int;

    BEGIN TRY
        BEGIN TRAN;

        IF NOT EXISTS (SELECT 1 FROM SalesOrderDetails WHERE sd_order_no = @so_id)
            INSERT INTO SalesDeleteHistory
            (sdh_sale_type, sdh_delete_type, sdh_ref_id, sdh_so_id, sdh_invoice_date, sdh_data, sdh_reason, sdh_cre_by, sdh_cre_date)
            SELECT 'Sales Order', 'Header', so_id, so_id, so_invoice_date,
                (SELECT
                    (SELECT * FROM SalesOrders x WHERE x.so_id = @so_id FOR JSON PATH, INCLUDE_NULL_VALUES) AS SalesOrders
                 FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
                @reason, @user, dbo.GetGulfTime()
            FROM SalesOrders
            WHERE so_id = @so_id;

        WHILE 1 = 1
        BEGIN
            SET @next_id = NULL;

            SELECT TOP 1 @next_id = sd_id
            FROM SalesOrderDetails
            WHERE sd_order_no = @so_id AND sd_id > @sd_id
            ORDER BY sd_id;

            IF @next_id IS NULL
                BREAK;

            SET @sd_id = @next_id;
            EXEC backupAndDeleteSalesOrderDetail @sd_id, @user, @reason;
        END

        DELETE FROM SalesOrders WHERE so_id = @so_id;

        COMMIT TRAN;
        SET @message = 'Success';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRAN;
        SET @message = ERROR_MESSAGE();
    END CATCH
END
GO

CREATE OR ALTER PROC deletePostedSalesOrderDetail
    @id int,
    @user int,
    @reason nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @so_id int;

    SELECT @so_id = so.so_id
    FROM SalesOrderDetails d
    JOIN SalesOrders so ON so.so_id = d.sd_order_no
    WHERE d.sd_id = @id AND ISNULL(so.so_posted_yn, 'N') = 'Y';

    IF @so_id IS NULL
    BEGIN
        SELECT 0 AS id, 'Sales Order line not found' AS message;
        RETURN;
    END

    BEGIN TRY
        BEGIN TRAN;

        EXEC backupAndDeleteSalesOrderDetail @id, @user, @reason;
        EXEC updateSalesOrderTotals @so_id;

        COMMIT TRAN;
        SELECT 1 AS id, 'Success' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRAN;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH
END
GO

CREATE OR ALTER PROC getSalesOrderDeleteInfo
    @so_id int,
    @sd_id int,
    @user int
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @info TABLE (di_id int IDENTITY(1,1), di_type varchar(10), di_text nvarchar(300));
    DECLARE @count int, @recent int, @old int, @adapter int;

    SELECT * INTO #lines FROM dbo.fn_getSalesOrderDeleteLines(@so_id, @sd_id);

    SELECT @count = COUNT(*),
           @recent = ISNULL(SUM(CASE WHEN posted = 'Y' AND latest = 'Y' THEN 1 ELSE 0 END), 0),
           @old = ISNULL(SUM(CASE WHEN posted = 'Y' AND latest = 'N' THEN 1 ELSE 0 END), 0),
           @adapter = ISNULL(SUM(CASE WHEN has_adapter = 'Y' THEN 1 ELSE 0 END), 0)
    FROM #lines;

    IF @sd_id > 0
    BEGIN
        IF @count = 0
            INSERT INTO @info (di_type, di_text) VALUES ('Denied', 'Sales Order line not found.');
        ELSE
            INSERT INTO @info (di_type, di_text)
            SELECT 'Info', CASE
                WHEN posted = 'N' THEN 'Delete serial ' + sd_serial_no + ' from Sales Order ' + CAST(so_id AS varchar(20)) + '?'
                WHEN latest = 'Y' THEN 'This laptop will go back to stock.'
                WHEN next_text IS NULL THEN 'This laptop has newer sales or returns after this one. Its stock won''t change.'
                ELSE 'This laptop was ' + next_text + ' after this sale. Its stock won''t change.'
            END
            FROM #lines;
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM SalesOrders WHERE so_id = @so_id)
            INSERT INTO @info (di_type, di_text) VALUES ('Denied', 'Sales Order not found.');
        ELSE
        BEGIN
            INSERT INTO @info (di_type, di_text)
            VALUES ('Info', 'This Sales Order has ' + CAST(@count AS varchar(10)) + ' serials. All will be deleted.');

            IF @recent > 0
                INSERT INTO @info (di_type, di_text)
                VALUES ('Info', CAST(@recent AS varchar(10)) + ' will go back to stock.');

            IF @old > 0
                INSERT INTO @info (di_type, di_text)
                VALUES ('Info', CAST(@old AS varchar(10)) + ' were returned or sold again later. Their stock won''t change.');
        END
    END

    IF @adapter > 0
        INSERT INTO @info (di_type, di_text)
        VALUES ('Info', CASE WHEN @sd_id > 0 THEN 'Adapter stock will be updated.'
                             ELSE 'Adapter stock will be updated for ' + CAST(@adapter AS varchar(10)) + ' of the serials.' END);

    INSERT INTO @info (di_type, di_text)
    SELECT 'Warning', 'A return exists for serial ' + sd_serial_no + '. The return will stay.'
    FROM #lines WHERE has_return = 'Y';

    INSERT INTO @info (di_type, di_text)
    SELECT 'Warning', 'A warranty claim exists for serial ' + sd_serial_no + '. The claim will stay.'
    FROM #lines WHERE has_warranty = 'Y';

    IF @recent > 0 AND dbo.fn_hasOption(@user, 'DeleteRecentSale') = 'N'
        INSERT INTO @info (di_type, di_text) VALUES ('Denied', 'You don''t have permission to delete recent sales.');

    IF @old > 0 AND dbo.fn_hasOption(@user, 'DeleteOldSale') = 'N'
        INSERT INTO @info (di_type, di_text) VALUES ('Denied', 'You don''t have permission to delete older sales.');

    SELECT di_type, di_text FROM @info ORDER BY di_id;
END
GO

CREATE OR ALTER proc [dbo].[deleteSalesOrder]  @id int, @user int = 0, @reason nvarchar(500) = NULL as 
begin 

	declare @message varchar(500) = '';

	if exists (select * from salesOrders  where so_id=@id)
	begin 

		exec backupAndDeleteSalesOrder @id, @user, @reason, @message output

		if @message <> 'Success'
		begin
			select 0 id, @message message
			return
		end

		delete  from salesOrders  where so_id=@id
		
		select 1 id,'Success' message 
	end 
	else
	begin 

		select 1 id,'No Data Found' message 

	end 

end
GO

CREATE OR ALTER PROCEDURE [dbo].[deleteSalesOrderDetail] 
    @id INT,
    @user INT,
    @reason NVARCHAR(500) = NULL
AS
BEGIN
    DECLARE @sd_price DECIMAL(10, 2) = 0.0;
    DECLARE @so_id INT = 0;
    DECLARE @so_vat_amt_type VARCHAR(35);
	declare @so_qty int =0;
    DECLARE @total_price DECIMAL(10, 2) = 0.0;
    DECLARE @vat_percentage DECIMAL(5, 2) = 5.0;
    DECLARE @new_vat_amount DECIMAL(10, 2) = 0.0;
    DECLARE @new_sales_price DECIMAL(10, 2) = 0.0;
	

    IF EXISTS (
        SELECT * 
        FROM SalesOrders 
        JOIN SalesOrderDetails ON sd_order_no = so_id
        WHERE sd_id = @id AND ISNULL(so_posted_yn, 'N') = 'N'
    )
    BEGIN
        SELECT 
            @so_id = so_id,
            @sd_price = SUM(sd_price),
            @so_vat_amt_type = so_vat_amt_type
        FROM SalesOrders
        JOIN SalesOrderDetails ON sd_order_no = so_id
        WHERE sd_id = @id
        GROUP BY so_id, so_vat_amt_type;

        EXEC backupAndDeleteSalesOrderDetail @id, @user, @reason;

        SELECT @total_price = SUM(sd_price),@so_qty=count(*)
        FROM SalesOrderDetails
        WHERE sd_order_no = @so_id;

        IF @so_vat_amt_type = 'Inclusive'
        BEGIN
            SET @new_vat_amount = ROUND((@total_price * @vat_percentage) / (100 + @vat_percentage), 2);
            SET @new_sales_price = ROUND(@total_price - @new_vat_amount, 2);
        END
        ELSE IF @so_vat_amt_type = 'Exclusive'
        BEGIN
            SET @new_vat_amount = ROUND(@total_price * (@vat_percentage / 100), 2);
            SET @new_sales_price = @total_price;
            SET @total_price = ROUND(@new_sales_price + @new_vat_amount, 2);
        END
        ELSE IF @so_vat_amt_type = 'Import'
        BEGIN
            SET @new_sales_price = @total_price;
            SET @new_vat_amount = 0;
        END
        ELSE
        BEGIN
            SET @new_sales_price = ROUND(@total_price, 2);
            SET @new_vat_amount = 0;
        END

        UPDATE SalesOrders
        SET so_total_price = @total_price,
            so_sales_price = @new_sales_price,
            so_vat_amt = @new_vat_amount,
			so_qty=@so_qty,
            so_cre_by = @user,
            so_cre_date = [dbo].[GetGulfTime]()
        WHERE so_id = @so_id;

        SELECT 1 AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        SELECT 0 AS id, 'Sales Order Posted Or Not Found !!' AS message;
    END
END
GO
