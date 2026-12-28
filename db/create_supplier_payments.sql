-- =====================================================================
-- Supplier payments — money paid to a supplier against Qbizo purchase bills (Qbizo itself is read-only and has no
-- supplier payment entries, so they are recorded here).
--   * SupplierPayments (spm_): date, shop, Qbizo supplier account (spm_supplier_id = Qbizo Accounts.AccountID) + name,
--     amount, paid by Cash (cash box) or Bank (spm_account), reference, remarks, posted mark (keyed into Qbizo).
--   * Cash payments reduce the shop's expected cash in Daily Cash and the money book cash box; bank payments are in the
--     bank ledger (fn_bankMovements) and the expected bank balance (both in create_money_book.sql, sort 12).
--   * The Supplier Payments report (Offline ERP / staff app) takes them off the Qbizo supplier balance unless posted.
--
-- Re-runnable. Run BEFORE create_money_book.sql (which reads this table) and after create_cash_management.sql.
-- =====================================================================

IF OBJECT_ID('dbo.SupplierPayments', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.SupplierPayments (
        spm_id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_SupplierPayments PRIMARY KEY,
        spm_date          DATE           NOT NULL,
        spm_shop          INT            NOT NULL,
        spm_supplier_id   BIGINT         NULL,          -- Qbizo Accounts.AccountID (Accounts Payable)
        spm_supplier_name NVARCHAR(200)  NOT NULL,
        spm_amount        DECIMAL(14,2)  NOT NULL CONSTRAINT CK_SupplierPayments_amount CHECK (spm_amount > 0),
        spm_payment_mode  VARCHAR(10)    NOT NULL CONSTRAINT CK_SupplierPayments_mode CHECK (spm_payment_mode IN ('Cash', 'Bank')),
        spm_account       INT            NULL,          -- BankAccounts (Bank only)
        spm_reference     NVARCHAR(100)  NULL,
        spm_remarks       NVARCHAR(500)  NULL,
        spm_posted_yn     CHAR(1)        NOT NULL CONSTRAINT DF_SupplierPayments_posted DEFAULT 'N',
        spm_voucher_no    NVARCHAR(50)   NULL,
        spm_posted_date   DATE           NULL,
        spm_posted_by     INT            NULL,
        spm_cre_by        INT            NULL,
        spm_cre_date      DATETIME       NULL,
        spm_upd_by        INT            NULL,
        spm_upd_date      DATETIME       NULL
    );
    CREATE INDEX IX_SupplierPayments_date ON dbo.SupplierPayments (spm_date);
    CREATE INDEX IX_SupplierPayments_shop_date ON dbo.SupplierPayments (spm_shop, spm_date);
END;
GO

-- List for a period (shop 0 = all shops), newest first.
CREATE OR ALTER PROCEDURE dbo.getSupplierPayments
    @shop      INT  = 0,
    @from_date DATE = NULL,
    @to_date   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @to_date = ISNULL(@to_date, CAST(dbo.GetGulfTime() AS DATE));
    SET @from_date = ISNULL(@from_date, DATEADD(MONTH, -3, @to_date));
    SELECT p.spm_id, CONVERT(VARCHAR(10), p.spm_date, 120) AS spm_date, p.spm_shop, s.s_name AS shop_name,
           p.spm_supplier_id, p.spm_supplier_name, p.spm_amount, p.spm_payment_mode, p.spm_account, b.ba_name AS account_name,
           ISNULL(p.spm_reference, N'') AS spm_reference, ISNULL(p.spm_remarks, N'') AS spm_remarks,
           p.spm_posted_yn, ISNULL(p.spm_voucher_no, N'') AS spm_voucher_no, CONVERT(VARCHAR(10), p.spm_posted_date, 120) AS spm_posted_date,
           ISNULL(u.u_name, N'') AS created_by
    FROM dbo.SupplierPayments p
    LEFT JOIN dbo.Shops s ON s.s_id = p.spm_shop
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = p.spm_account
    LEFT JOIN dbo.Users u ON u.u_id = p.spm_cre_by
    WHERE p.spm_date >= @from_date AND p.spm_date <= @to_date AND (ISNULL(@shop, 0) = 0 OR p.spm_shop = @shop)
    ORDER BY p.spm_date DESC, p.spm_id DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateSupplierPayment
    @spm_id            INT,
    @spm_date          DATE,
    @spm_shop          INT,
    @spm_supplier_id   BIGINT,
    @spm_supplier_name NVARCHAR(200),
    @spm_amount        DECIMAL(14,2),
    @spm_payment_mode  VARCHAR(10),
    @spm_account       INT,
    @spm_reference     NVARCHAR(100),
    @spm_remarks       NVARCHAR(500),
    @user              INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @spm_id            = ISNULL(@spm_id, 0);
    SET @spm_supplier_id   = NULLIF(@spm_supplier_id, 0);
    SET @spm_supplier_name = NULLIF(LTRIM(RTRIM(@spm_supplier_name)), N'');
    SET @spm_payment_mode  = ISNULL(NULLIF(@spm_payment_mode, ''), 'Cash');
    SET @spm_account       = CASE WHEN @spm_payment_mode = 'Bank' THEN NULLIF(@spm_account, 0) END;
    SET @spm_reference     = NULLIF(LTRIM(RTRIM(@spm_reference)), N'');
    SET @spm_remarks       = NULLIF(LTRIM(RTRIM(@spm_remarks)), N'');

    IF @spm_id > 0 AND NOT EXISTS (SELECT 1 FROM dbo.SupplierPayments WHERE spm_id = @spm_id)
    BEGIN SELECT 0 AS id, 'This payment no longer exists' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.SupplierPayments WHERE spm_id = @spm_id AND spm_posted_yn = 'Y')
    BEGIN SELECT 0 AS id, 'This payment is marked as posted in Qbizo. Unmark it before changing it.' AS message; RETURN; END;
    IF @spm_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END;
    IF @spm_date > CAST(dbo.GetGulfTime() AS DATE)
    BEGIN SELECT 0 AS id, 'The payment date cannot be in the future' AS message; RETURN; END;
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @spm_shop)
    BEGIN SELECT 0 AS id, 'Please select a shop' AS message; RETURN; END;
    IF @spm_supplier_name IS NULL
    BEGIN SELECT 0 AS id, 'Please select the supplier' AS message; RETURN; END;
    IF ISNULL(@spm_amount, 0) <= 0
    BEGIN SELECT 0 AS id, 'Amount must be greater than zero' AS message; RETURN; END;
    IF @spm_payment_mode NOT IN ('Cash', 'Bank')
    BEGIN SELECT 0 AS id, 'Paid by must be Cash or Bank' AS message; RETURN; END;
    IF @spm_payment_mode = 'Bank' AND @spm_account IS NULL
    BEGIN SELECT 0 AS id, 'Please select the bank account the payment was made from' AS message; RETURN; END;
    IF @spm_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @spm_account
                                                AND (ba_shop IS NULL OR ba_shop = @spm_shop))
    BEGIN SELECT 0 AS id, 'This bank account does not belong to the selected shop' AS message; RETURN; END;

    -- Daily Cash days affected before and after the change
    DECLARE @old_shop INT, @old_date DATE;
    SELECT @old_shop = spm_shop, @old_date = spm_date FROM dbo.SupplierPayments WHERE spm_id = @spm_id;

    BEGIN TRY
        BEGIN TRAN;
        IF @spm_id = 0
        BEGIN
            INSERT INTO dbo.SupplierPayments (spm_date, spm_shop, spm_supplier_id, spm_supplier_name, spm_amount, spm_payment_mode,
                                              spm_account, spm_reference, spm_remarks, spm_cre_by, spm_cre_date)
            VALUES (@spm_date, @spm_shop, @spm_supplier_id, @spm_supplier_name, @spm_amount, @spm_payment_mode,
                    @spm_account, @spm_reference, @spm_remarks, @user, dbo.GetGulfTime());
            SET @spm_id = CAST(SCOPE_IDENTITY() AS INT);
        END
        ELSE
        BEGIN
            UPDATE dbo.SupplierPayments
            SET spm_date = @spm_date, spm_shop = @spm_shop, spm_supplier_id = @spm_supplier_id, spm_supplier_name = @spm_supplier_name,
                spm_amount = @spm_amount, spm_payment_mode = @spm_payment_mode, spm_account = @spm_account,
                spm_reference = @spm_reference, spm_remarks = @spm_remarks, spm_upd_by = @user, spm_upd_date = dbo.GetGulfTime()
            WHERE spm_id = @spm_id;
        END;

        EXEC dbo.recalcDailyCashFor @spm_shop, @spm_date;
        IF @old_shop IS NOT NULL EXEC dbo.recalcDailyCashFor @old_shop, @old_date;

        COMMIT;
        SELECT @spm_id AS id, 'Payment saved' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteSupplierPayment
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE, @posted CHAR(1);
    SELECT @shop = spm_shop, @date = spm_date, @posted = spm_posted_yn FROM dbo.SupplierPayments WHERE spm_id = @id;
    IF @shop IS NULL
    BEGIN SELECT 0 AS id, 'This payment no longer exists' AS message; RETURN; END;
    IF @posted = 'Y'
    BEGIN SELECT 0 AS id, 'This payment is marked as posted in Qbizo. Unmark it before deleting it.' AS message; RETURN; END;
    DELETE FROM dbo.SupplierPayments WHERE spm_id = @id;
    EXEC dbo.recalcDailyCashFor @shop, @date;
    SELECT @id AS id, 'Payment deleted' AS message;
END;
GO

-- Posted mark: the payment has been keyed into Qbizo (then the report reads it from Qbizo and does not count it again).
CREATE OR ALTER PROCEDURE dbo.markSupplierPaymentPosted
    @id         INT,
    @posted     CHAR(1),
    @voucher_no NVARCHAR(50),
    @user       INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.SupplierPayments WHERE spm_id = @id)
    BEGIN SELECT 0 AS id, 'This payment no longer exists' AS message; RETURN; END;
    IF @posted = 'Y'
        UPDATE dbo.SupplierPayments
        SET spm_posted_yn = 'Y', spm_voucher_no = NULLIF(LTRIM(RTRIM(@voucher_no)), N''),
            spm_posted_date = CAST(dbo.GetGulfTime() AS DATE), spm_posted_by = @user
        WHERE spm_id = @id;
    ELSE
        UPDATE dbo.SupplierPayments
        SET spm_posted_yn = 'N', spm_voucher_no = NULL, spm_posted_date = NULL, spm_posted_by = NULL
        WHERE spm_id = @id;
    SELECT @id AS id, CASE WHEN @posted = 'Y' THEN 'Marked as posted' ELSE 'Posted mark removed' END AS message;
END;
GO

SELECT COUNT(*) AS supplier_payments FROM dbo.SupplierPayments;
GO
