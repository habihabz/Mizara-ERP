/* =====================================================================================================
   Product photos of Qbizo items, kept in the ERP (Qbizo's own ItemImages table is empty and Qbizo is read-only).
   Web page Offline ERP > Product Photos (route qbizo-item-photos) and staff app screen "Product Photos" (key item_photos):
   items without a photo, scan a barcode, take / upload several photos, view and delete them.
   A photo of an item that is also a shop product (ProductVariants.pv_qbizo_item) is added to the shop product's images
   too, so it shows on shop.mizarafancy.com. Files live in the website images folder (served by /api/Public/image/<file>).
   Run after create_products.sql and create_shop_qbizo_import.sql. Safe to re-run.
   ===================================================================================================== */
SET NOCOUNT ON;
GO

IF OBJECT_ID('dbo.ItemPhotos', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.ItemPhotos (
        ip_id       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ItemPhotos PRIMARY KEY,
        ip_item     BIGINT NOT NULL,                 -- Qbizo ItemMaster.ItemID
        ip_code     NVARCHAR(50) NULL,               -- Qbizo item code / name / barcode when the photo was taken
        ip_name     NVARCHAR(200) NULL,
        ip_barcode  VARCHAR(20) NULL,
        ip_file     VARCHAR(100) NOT NULL,           -- website images folder
        ip_sort     INT NOT NULL CONSTRAINT DF_ItemPhotos_sort DEFAULT 0,
        ip_cre_by   INT NULL,
        ip_cre_date DATETIME NOT NULL CONSTRAINT DF_ItemPhotos_cre DEFAULT dbo.GetGulfTime()
    );
    CREATE INDEX IX_ItemPhotos_item ON dbo.ItemPhotos (ip_item, ip_sort);
END
GO

/* Photo counts of every item that has one: own photos and the photos of its shop product (online lookups included). */
CREATE OR ALTER PROCEDURE dbo.getItemPhotoCounts
AS
BEGIN
    SET NOCOUNT ON;
    ;WITH own AS (SELECT ip_item AS item, COUNT(*) AS photos, MIN(ip_file) AS first_file FROM dbo.ItemPhotos GROUP BY ip_item),
    shop AS (SELECT v.pv_qbizo_item AS item, MAX(v.pv_product) AS product, COUNT(i.pi_id) AS shop_photos
             FROM dbo.ProductVariants v LEFT JOIN dbo.ProductImages i ON i.pi_product = v.pv_product
             WHERE v.pv_qbizo_item IS NOT NULL GROUP BY v.pv_qbizo_item)
    SELECT COALESCE(o.item, s.item) AS item, ISNULL(o.photos, 0) AS photos, ISNULL(s.shop_photos, 0) AS shop_photos, s.product,
           -- own main photo, else the shop product's first image (so items with shop photos show a picture too)
           COALESCE((SELECT TOP 1 x.ip_file FROM dbo.ItemPhotos x WHERE x.ip_item = COALESCE(o.item, s.item) ORDER BY x.ip_sort, x.ip_id),
                    (SELECT TOP 1 i.pi_file FROM dbo.ProductImages i WHERE i.pi_product = s.product ORDER BY i.pi_sort, i.pi_id)) AS main_file
    FROM own o FULL JOIN shop s ON s.item = o.item;
END
GO

/* Photos of one item: 1 own photos, 2 the shop product's images that are not own photos (e.g. found online by barcode). */
CREATE OR ALTER PROCEDURE dbo.getItemPhotos @item BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ip_id, ip_item, ip_file, ip_sort, ip_cre_date, u.u_name AS added_by
    FROM dbo.ItemPhotos p LEFT JOIN dbo.Users u ON u.u_id = p.ip_cre_by
    WHERE ip_item = @item ORDER BY ip_sort, ip_id;

    DECLARE @product INT = (SELECT TOP 1 pv_product FROM dbo.ProductVariants WHERE pv_qbizo_item = @item);
    SELECT i.pi_id, i.pi_file, i.pi_credit, @product AS product
    FROM dbo.ProductImages i
    WHERE i.pi_product = @product AND NOT EXISTS (SELECT 1 FROM dbo.ItemPhotos p WHERE p.ip_item = @item AND p.ip_file = i.pi_file)
    ORDER BY i.pi_sort, i.pi_id;
END
GO

/* Files of an item's photos in order (shop import uses them before looking online). */
CREATE OR ALTER PROCEDURE dbo.getItemPhotoFiles @item BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ip_file AS [Value] FROM dbo.ItemPhotos WHERE ip_item = @item ORDER BY ip_sort, ip_id;
END
GO

/* Adds a photo to an item (last in order) and to its shop product's images. */
CREATE OR ALTER PROCEDURE dbo.addItemPhoto @item BIGINT, @code NVARCHAR(50), @name NVARCHAR(200), @barcode VARCHAR(20), @file VARCHAR(100), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @item IS NULL OR @item <= 0 OR NULLIF(LTRIM(RTRIM(@file)), '') IS NULL
    BEGIN SELECT 0 AS id, 'Item or photo missing' AS message; RETURN; END;
    IF (SELECT COUNT(*) FROM dbo.ItemPhotos WHERE ip_item = @item) >= 12
    BEGIN SELECT 0 AS id, 'This item already has 12 photos. Delete one first.' AS message; RETURN; END;

    BEGIN TRY
        BEGIN TRAN;
        DECLARE @sort INT = ISNULL((SELECT MAX(ip_sort) FROM dbo.ItemPhotos WHERE ip_item = @item), -1) + 1;
        INSERT INTO dbo.ItemPhotos (ip_item, ip_code, ip_name, ip_barcode, ip_file, ip_sort, ip_cre_by, ip_cre_date)
        VALUES (@item, LEFT(@code, 50), LEFT(@name, 200), LEFT(@barcode, 20), @file, @sort, @user, dbo.GetGulfTime());
        DECLARE @id INT = CAST(SCOPE_IDENTITY() AS INT);

        DECLARE @product INT = (SELECT TOP 1 pv_product FROM dbo.ProductVariants WHERE pv_qbizo_item = @item);
        DECLARE @hadImages BIT = CASE WHEN EXISTS (SELECT 1 FROM dbo.ProductImages WHERE pi_product = @product) THEN 1 ELSE 0 END;
        IF @product IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.ProductImages WHERE pi_product = @product AND pi_file = @file)
            INSERT INTO dbo.ProductImages (pi_product, pi_variant, pi_file, pi_alt, pi_sort)
            SELECT @product, NULL, @file, p.pr_name, ISNULL((SELECT MAX(pi_sort) FROM dbo.ProductImages WHERE pi_product = @product), -1) + 1
            FROM dbo.Products p WHERE p.pr_id = @product;
        -- our own photo replaces photos found online by barcode (open product databases: often customers' hand-held shots)
        IF @product IS NOT NULL
            DELETE FROM dbo.ProductImages WHERE pi_product = @product AND pi_credit IS NOT NULL AND pi_file <> @file
              AND NOT EXISTS (SELECT 1 FROM dbo.ItemPhotos x WHERE x.ip_file = dbo.ProductImages.pi_file);
        -- a shop product kept hidden because it had no photo (Add from Qbizo) goes online with its first photo
        IF @product IS NOT NULL AND @hadImages = 0
            UPDATE dbo.Products SET pr_show_online_yn = 'Y' WHERE pr_id = @product AND pr_show_online_yn = 'N' AND pr_active_yn = 'Y';
        COMMIT;
        SELECT @id AS id, 'Photo added' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH
END
GO

/* Deletes an item photo (and the same file from its shop product); returns the file name so the server can remove it. */
CREATE OR ALTER PROCEDURE dbo.deleteItemPhoto @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @file VARCHAR(100), @item BIGINT;
    SELECT @file = ip_file, @item = ip_item FROM dbo.ItemPhotos WHERE ip_id = @id;
    IF @file IS NULL BEGIN SELECT 0 AS id, 'Photo not found' AS message; RETURN; END;
    DELETE FROM dbo.ItemPhotos WHERE ip_id = @id;
    DELETE i FROM dbo.ProductImages i JOIN dbo.ProductVariants v ON v.pv_product = i.pi_product
    WHERE v.pv_qbizo_item = @item AND i.pi_file = @file;
    -- the file is still used elsewhere (another item, a web product, a slide): keep it
    SELECT @id AS id,
           CASE WHEN EXISTS (SELECT 1 FROM dbo.ItemPhotos WHERE ip_file = @file) OR EXISTS (SELECT 1 FROM dbo.ProductImages WHERE pi_file = @file)
                THEN 'KEEP' ELSE @file END AS message;
END
GO

/* Makes a photo the main (first) one of its item, and of its shop product. */
CREATE OR ALTER PROCEDURE dbo.setItemPhotoMain @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @item BIGINT, @file VARCHAR(100);
    SELECT @item = ip_item, @file = ip_file FROM dbo.ItemPhotos WHERE ip_id = @id;
    IF @item IS NULL BEGIN SELECT 0 AS id, 'Photo not found' AS message; RETURN; END;
    UPDATE dbo.ItemPhotos SET ip_sort = CASE WHEN ip_id = @id THEN 0 ELSE ip_sort + 1 END WHERE ip_item = @item;
    UPDATE i SET pi_sort = CASE WHEN i.pi_file = @file THEN 0 ELSE i.pi_sort + 1 END
    FROM dbo.ProductImages i JOIN dbo.ProductVariants v ON v.pv_product = i.pi_product WHERE v.pv_qbizo_item = @item;
    SELECT @id AS id, 'Main photo set' AS message;
END
GO

/* Deletes a photo of the item's shop product (e.g. a customer's photo found online by barcode) so a better one can be added.
   message = the file to remove, or KEEP when another product / item photo still uses it.
   A product left with no photo is hidden from the shop until one is added (addItemPhoto shows it again). */
CREATE OR ALTER PROCEDURE dbo.deleteItemShopPhoto @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @product INT, @file VARCHAR(400);
    SELECT @product = pi_product, @file = pi_file FROM dbo.ProductImages WHERE pi_id = @id;
    IF @product IS NULL BEGIN SELECT 0 AS id, 'Photo not found' AS message; RETURN; END;
    -- only photos of shop products made from Qbizo items (Product Photos works on Qbizo items)
    IF NOT EXISTS (SELECT 1 FROM dbo.ProductVariants WHERE pv_product = @product AND pv_qbizo_item IS NOT NULL)
    BEGIN SELECT 0 AS id, 'Delete this photo in Online Shop > Products' AS message; RETURN; END;
    BEGIN TRY
        BEGIN TRAN;
        DELETE FROM dbo.ProductImages WHERE pi_id = @id;
        DELETE FROM dbo.ItemPhotos WHERE ip_file = @file
            AND ip_item IN (SELECT pv_qbizo_item FROM dbo.ProductVariants WHERE pv_product = @product);
        IF NOT EXISTS (SELECT 1 FROM dbo.ProductImages WHERE pi_product = @product)
            UPDATE dbo.Products SET pr_show_online_yn = 'N' WHERE pr_id = @product;
        COMMIT;
        SELECT @id AS id,
               CASE WHEN EXISTS (SELECT 1 FROM dbo.ProductImages WHERE pi_file = @file)
                      OR EXISTS (SELECT 1 FROM dbo.ItemPhotos WHERE ip_file = @file) THEN 'KEEP' ELSE @file END AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH
END
GO

-- Web page Offline ERP > Product Photos, its own menu beside Items & Stock
-- (link starts with qbizo- so checkQbizoAccess lets the role read Qbizo)
DECLARE @menuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF @menuId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-item-photos')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Product Photos', 'qbizo-item-photos', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
-- an earlier copy of this script put it under Catalog: move it
UPDATE dbo.Menus SET m_parrent = @menuId WHERE m_link = 'qbizo-item-photos' AND @menuId IS NOT NULL AND m_parrent <> @menuId;
-- role 1, the Owner role and every role that has Catalog > Products or Offline ERP > Items & Stock
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner'
            UNION SELECT r.rm_role FROM dbo.RoleMenu r JOIN dbo.Menus mm ON mm.m_id = r.rm_menu WHERE mm.m_link IN ('products', 'qbizo-items')) x
WHERE m.m_link = 'qbizo-item-photos' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);
-- the Offline ERP parent for those roles
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT DISTINCT r.rm_role, @menuId, 1, dbo.GetGulfTime()
FROM dbo.RoleMenu r JOIN dbo.Menus m ON m.m_id = r.rm_menu
WHERE m.m_link = 'qbizo-item-photos' AND @menuId IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu x WHERE x.rm_role = r.rm_role AND x.rm_menu = @menuId);
GO

-- Staff app screen "Product Photos" (key item_photos): role 1 and Owner, on the home screen
IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'item_photos')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('item_photos', 'Product Photos', 'Scan a product, take photos; items without a photo', 'fa-camera', 23);
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT x.role_id, m.mm_id, m.mm_sort, 'Y'
    FROM dbo.MobileMenus m
    CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner') x
    WHERE m.mm_key = 'item_photos' AND NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu r WHERE r.mrm_role = x.role_id AND r.mrm_menu = m.mm_id);
END
ELSE
    PRINT 'Run create_mobile_menus.sql first (MobileMenus missing).';
GO

SELECT m_id, m_name, m_link, m_parrent FROM dbo.Menus WHERE m_link = 'qbizo-item-photos';
SELECT mm_id, mm_key, mm_name FROM dbo.MobileMenus WHERE mm_key = 'item_photos';
GO
