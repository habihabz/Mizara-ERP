/* =====================================================================================================
   Mizara ERP — online shop products from Qbizo (Catalog > Products > Add from Qbizo).
   Run after create_products.sql, create_shop.sql and create_orders.sql. Re-runnable.

   A picked Qbizo item becomes a catalog product with one variant (SKU = Qbizo item code), linked by
   ProductVariants.pv_qbizo_item. Photos found by barcode in the open product databases keep their
   credit in ProductImages.pi_credit (CC BY-SA, shown on the shop).
   Every 30 minutes WebStockSyncWorker calls shopSyncFromQbizo: price and MRP follow Qbizo, and stock
   = Qbizo stock − qty in online orders not yet shipped (Qbizo still counts those pieces), posted as a
   StockLedger 'Stock Count' row only when it differs.
   ===================================================================================================== */

-- Brand by name (created when new) and duplicate check, before saveProduct.
-- Returns id = brand id (0 = no brand), message 'OK' or the reason the item cannot be added.
CREATE OR ALTER PROCEDURE dbo.prepareQbizoProduct @item BIGINT, @brand NVARCHAR(100), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @dup NVARCHAR(200) = (SELECT TOP 1 p.pr_name FROM dbo.ProductVariants v JOIN dbo.Products p ON p.pr_id = v.pv_product WHERE v.pv_qbizo_item = @item);
    IF @dup IS NOT NULL BEGIN SELECT 0 AS id, CONCAT('Already in the catalog as "', @dup, '"') AS message; RETURN; END;

    SET @brand = NULLIF(LTRIM(RTRIM(@brand)), '');
    IF @brand IS NULL OR @brand = 'GENERAL' BEGIN SELECT 0 AS id, 'OK' AS message; RETURN; END;

    DECLARE @id INT = (SELECT TOP 1 ma_id FROM dbo.Make WHERE ma_name = @brand ORDER BY ma_id);
    IF @id IS NULL
    BEGIN
        DECLARE @slug VARCHAR(150) = NULLIF(dbo.fn_slugify(@brand), '');
        IF @slug IS NULL OR EXISTS (SELECT 1 FROM dbo.Make WHERE ma_slug = @slug) SET @slug = NULL;
        INSERT INTO dbo.Make (ma_name, ma_slug, ma_show_online_yn, ma_sort, ma_active_yn, ma_cre_by, ma_cre_date)
        VALUES (LEFT(@brand, 100), @slug, 'Y', 0, 'Y', @user, dbo.GetGulfTime());
        SET @id = CAST(SCOPE_IDENTITY() AS INT);
        IF @slug IS NULL UPDATE dbo.Make SET ma_slug = CONCAT(ISNULL(NULLIF(dbo.fn_slugify(@brand), ''), 'brand'), '-', @id) WHERE ma_id = @id;
    END;
    SELECT @id AS id, 'OK' AS message;
END;
GO

-- After saveProduct: link the default variant to the Qbizo item and store the photo credit.
CREATE OR ALTER PROCEDURE dbo.linkQbizoProduct @product INT, @item BIGINT, @credit NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @v INT = (SELECT TOP 1 pv_id FROM dbo.ProductVariants WHERE pv_product = @product ORDER BY CASE WHEN pv_is_default_yn = 'Y' THEN 0 ELSE 1 END, pv_sort, pv_id);
    IF @v IS NULL BEGIN SELECT 0 AS id, 'Product not found' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.ProductVariants WHERE pv_qbizo_item = @item AND pv_id <> @v)
    BEGIN SELECT 0 AS id, 'This Qbizo item is linked to another product' AS message; RETURN; END;
    UPDATE dbo.ProductVariants SET pv_qbizo_item = @item WHERE pv_id = @v;
    IF NULLIF(LTRIM(RTRIM(@credit)), '') IS NOT NULL
        UPDATE dbo.ProductImages SET pi_credit = LEFT(LTRIM(RTRIM(@credit)), 200) WHERE pi_product = @product;
    SELECT @v AS id, 'Success' AS message;
END;
GO

-- Qbizo items linked to catalog variants (the worker asks Qbizo only for these).
CREATE OR ALTER PROCEDURE dbo.getQbizoLinkedItems
AS
BEGIN
    SET NOCOUNT ON;
    SELECT pv_qbizo_item AS [Value] FROM dbo.ProductVariants WHERE pv_qbizo_item IS NOT NULL;
END;
GO

-- @json = [{"item":123,"price":199,"mrp":250,"stock":7}, ...] from Qbizo. Returns id = variants whose stock changed.
CREATE OR ALTER PROCEDURE dbo.shopSyncFromQbizo @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF ISJSON(@json) <> 1 BEGIN SELECT 0 AS id, 'Invalid data' AS message; RETURN; END;

    DECLARE @q TABLE (item BIGINT PRIMARY KEY, price DECIMAL(14,2), mrp DECIMAL(14,2), stock DECIMAL(12,2));
    INSERT INTO @q (item, price, mrp, stock)
    SELECT item, MAX(price), MAX(mrp), MAX(stock)
    FROM OPENJSON(@json) WITH (item BIGINT, price DECIMAL(14,2), mrp DECIMAL(14,2), stock DECIMAL(12,2))
    WHERE item IS NOT NULL GROUP BY item;

    BEGIN TRAN;
    UPDATE v SET pv_price = CASE WHEN q.price > 0 THEN q.price ELSE v.pv_price END,
                 pv_mrp = CASE WHEN q.mrp > CASE WHEN q.price > 0 THEN q.price ELSE v.pv_price END THEN q.mrp ELSE NULL END
    FROM dbo.ProductVariants v JOIN @q q ON q.item = v.pv_qbizo_item;

    -- pieces in online orders not shipped yet are still on the Qbizo shelf
    DECLARE @s TABLE (variant INT PRIMARY KEY, diff DECIMAL(12,2), bal DECIMAL(12,2));
    INSERT INTO @s (variant, diff, bal)
    SELECT v.pv_id, t.target - v.pv_stock, t.target
    FROM dbo.ProductVariants v WITH (UPDLOCK, HOLDLOCK)
    JOIN @q q ON q.item = v.pv_qbizo_item
    OUTER APPLY (SELECT SUM(i.soi_qty) AS qty FROM dbo.ShopOrderItems i JOIN dbo.ShopOrders o ON o.so_id = i.soi_order
                 WHERE i.soi_variant = v.pv_id AND o.so_status IN ('Pending Payment', 'Placed', 'Confirmed', 'Ready to Ship')) o
    CROSS APPLY (SELECT CASE WHEN ISNULL(q.stock, 0) - ISNULL(o.qty, 0) > 0 THEN ISNULL(q.stock, 0) - ISNULL(o.qty, 0) ELSE 0 END AS target) t
    WHERE t.target <> v.pv_stock;

    UPDATE v SET pv_stock = s.bal FROM dbo.ProductVariants v JOIN @s s ON s.variant = v.pv_id;
    INSERT INTO dbo.StockLedger (stl_variant, stl_qty, stl_type, stl_balance, stl_remarks, stl_cre_by)
    SELECT variant, diff, 'Stock Count', bal, 'Qbizo stock sync', @user FROM @s;
    COMMIT;
    SELECT (SELECT COUNT(*) FROM @s) AS id, 'Success' AS message;
END;
GO

-- "Find real photo by barcode" on a product: adds the photo (main photo when the product has none) with its credit.
CREATE OR ALTER PROCEDURE dbo.addFoundProductPhoto @product INT, @file VARCHAR(100), @credit NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Products WHERE pr_id = @product) BEGIN SELECT 0 AS id, 'Product not found' AS message; RETURN; END;
    INSERT INTO dbo.ProductImages (pi_product, pi_variant, pi_file, pi_alt, pi_sort, pi_credit)
    SELECT @product, NULL, @file, LEFT(pr_name, 150), ISNULL((SELECT MAX(pi_sort) + 1 FROM dbo.ProductImages WHERE pi_product = @product), 0), NULLIF(LTRIM(RTRIM(@credit)), '')
    FROM dbo.Products WHERE pr_id = @product;
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
END;
GO
