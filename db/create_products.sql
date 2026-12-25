/*
    Product master (shared by the online shop, website, and later POS / purchasing / stock).
    Tables : Categories (tree), Make (= brands, extended), Attributes + AttributeValues,
             Products, ProductVariants (+ ProductVariantAttributes), ProductImages, ProductSpecs, StockLedger
    API    : CatalogController -> ICatalog -> CatalogRepository
    Pages  : categories, brands, attributes, products   (menu "Catalog")
    Every product has >= 1 variant: price, MRP, cost, SKU, barcode and stock live on the variant.
    Stock changes only through StockLedger (dbo.adjustStock / order SPs), never by editing pv_stock.
    Write SPs take one JSON object (@json) + @user and return SELECT id, message.
    Safe to re-run. Run as UTF-8 (sqlcmd -f 65001).
*/
SET NOCOUNT ON;
GO

/* ============================== Helpers ============================== */
-- URL key: lower-case a-z 0-9 and single dashes
CREATE OR ALTER FUNCTION dbo.fn_slugify (@s NVARCHAR(300))
RETURNS VARCHAR(150)
AS
BEGIN
    DECLARE @in VARCHAR(300) = LOWER(CAST(ISNULL(@s, '') AS VARCHAR(300)));
    DECLARE @out VARCHAR(150) = '', @i INT = 1, @ch CHAR(1);
    WHILE @i <= LEN(@in) AND LEN(@out) < 140
    BEGIN
        SET @ch = SUBSTRING(@in, @i, 1);
        SET @out += CASE WHEN @ch LIKE '[a-z0-9]' THEN @ch
                         WHEN @out = '' OR RIGHT(@out, 1) = '-' THEN ''
                         ELSE '-' END;
        SET @i += 1;
    END;
    IF RIGHT(@out, 1) = '-' SET @out = LEFT(@out, LEN(@out) - 1);
    RETURN @out;
END;
GO

/* ============================== Tables ============================== */
IF OBJECT_ID('dbo.Categories', 'U') IS NULL
CREATE TABLE dbo.Categories
(
    cat_id               INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Categories PRIMARY KEY,
    cat_name             NVARCHAR(100)  NOT NULL,
    cat_slug             VARCHAR(150)   NOT NULL,
    cat_parent           INT            NULL,      -- Categories.cat_id (NULL = top level)
    cat_description      NVARCHAR(1000) NULL,
    cat_image            VARCHAR(100)   NULL,      -- website images folder
    cat_icon             VARCHAR(30)    NULL,      -- icon key (gem, necklace, ring, lipstick, leaf, perfume, gift, bag, star)
    cat_sort             INT            NOT NULL CONSTRAINT DF_Categories_Sort DEFAULT (0),
    cat_show_online_yn   CHAR(1)        NOT NULL CONSTRAINT DF_Categories_Online DEFAULT ('Y'),
    cat_seo_title        NVARCHAR(150)  NULL,
    cat_seo_description  NVARCHAR(300)  NULL,
    cat_active_yn        CHAR(1)        NOT NULL CONSTRAINT DF_Categories_Active DEFAULT ('Y'),
    cat_cre_by           INT            NULL,
    cat_cre_date         DATETIME       NOT NULL CONSTRAINT DF_Categories_CreDate DEFAULT (dbo.GetGulfTime()),
    cat_upd_by           INT            NULL,
    cat_upd_date         DATETIME       NULL,
    CONSTRAINT UQ_Categories_Slug UNIQUE (cat_slug)
);
GO

-- Brands = legacy table Make (ma_): add online-shop columns
IF COL_LENGTH('dbo.Make', 'ma_slug') IS NULL           ALTER TABLE dbo.Make ADD ma_slug VARCHAR(150) NULL;
IF COL_LENGTH('dbo.Make', 'ma_logo') IS NULL           ALTER TABLE dbo.Make ADD ma_logo VARCHAR(100) NULL;
IF COL_LENGTH('dbo.Make', 'ma_description') IS NULL    ALTER TABLE dbo.Make ADD ma_description NVARCHAR(500) NULL;
IF COL_LENGTH('dbo.Make', 'ma_show_online_yn') IS NULL ALTER TABLE dbo.Make ADD ma_show_online_yn CHAR(1) NOT NULL CONSTRAINT DF_Make_Online DEFAULT ('Y') WITH VALUES;
IF COL_LENGTH('dbo.Make', 'ma_sort') IS NULL           ALTER TABLE dbo.Make ADD ma_sort INT NOT NULL CONSTRAINT DF_Make_Sort DEFAULT (0) WITH VALUES;
GO
UPDATE dbo.Make SET ma_slug = CONCAT(NULLIF(dbo.fn_slugify(ma_name), ''), CASE WHEN dbo.fn_slugify(ma_name) = '' THEN 'brand' END, '-', ma_id)
WHERE ma_slug IS NULL;
GO

IF OBJECT_ID('dbo.Attributes', 'U') IS NULL
CREATE TABLE dbo.Attributes
(
    at_id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Attributes PRIMARY KEY,
    at_name          NVARCHAR(60)  NOT NULL,      -- Colour, Size, Material, Shade, Volume …
    at_type          VARCHAR(10)   NOT NULL CONSTRAINT DF_Attributes_Type DEFAULT ('text')
                                   CONSTRAINT CK_Attributes_Type CHECK (at_type IN ('text', 'color')),
    at_filterable_yn CHAR(1)       NOT NULL CONSTRAINT DF_Attributes_Filter DEFAULT ('Y'),   -- shown as a shop filter
    at_sort          INT           NOT NULL CONSTRAINT DF_Attributes_Sort DEFAULT (0),
    at_active_yn     CHAR(1)       NOT NULL CONSTRAINT DF_Attributes_Active DEFAULT ('Y'),
    at_cre_by        INT           NULL,
    at_cre_date      DATETIME      NOT NULL CONSTRAINT DF_Attributes_CreDate DEFAULT (dbo.GetGulfTime()),
    CONSTRAINT UQ_Attributes_Name UNIQUE (at_name)
);
GO

IF OBJECT_ID('dbo.AttributeValues', 'U') IS NULL
CREATE TABLE dbo.AttributeValues
(
    av_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AttributeValues PRIMARY KEY,
    av_attribute INT           NOT NULL CONSTRAINT FK_AttributeValues_Attribute REFERENCES dbo.Attributes (at_id),
    av_value     NVARCHAR(60)  NOT NULL,
    av_color     VARCHAR(7)    NULL,             -- #RRGGBB swatch for at_type 'color'
    av_sort      INT           NOT NULL CONSTRAINT DF_AttributeValues_Sort DEFAULT (0),
    av_active_yn CHAR(1)       NOT NULL CONSTRAINT DF_AttributeValues_Active DEFAULT ('Y'),
    CONSTRAINT UQ_AttributeValues UNIQUE (av_attribute, av_value)
);
GO

IF OBJECT_ID('dbo.Products', 'U') IS NULL
CREATE TABLE dbo.Products
(
    pr_id               INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Products PRIMARY KEY,
    pr_code             NVARCHAR(30)   NOT NULL,      -- auto PRD00001
    pr_name             NVARCHAR(200)  NOT NULL,
    pr_slug             VARCHAR(150)   NOT NULL,
    pr_category         INT            NULL,          -- Categories.cat_id
    pr_brand            INT            NULL,          -- Make.ma_id
    pr_unit             NVARCHAR(20)   NULL,          -- MasterData 'Unit' name (Nos, Set, Pair, ml, g …)
    pr_short_desc       NVARCHAR(500)  NULL,
    pr_description      NVARCHAR(MAX)  NULL,          -- plain text, blank line = new paragraph
    pr_tags             NVARCHAR(400)  NULL,          -- extra search words, comma separated
    pr_hsn              VARCHAR(10)    NULL,
    pr_gst_rate         DECIMAL(5,2)   NOT NULL CONSTRAINT DF_Products_Gst DEFAULT (0),   -- %, prices include GST
    pr_weight_g         INT            NULL,          -- packed weight for shipping
    pr_length_cm        DECIMAL(6,1)   NULL,
    pr_width_cm         DECIMAL(6,1)   NULL,
    pr_height_cm        DECIMAL(6,1)   NULL,
    pr_show_online_yn   CHAR(1)        NOT NULL CONSTRAINT DF_Products_Online DEFAULT ('N'),
    pr_featured_yn      CHAR(1)        NOT NULL CONSTRAINT DF_Products_Featured DEFAULT ('N'),
    pr_new_arrival_yn   CHAR(1)        NOT NULL CONSTRAINT DF_Products_New DEFAULT ('N'),
    pr_anti_tarnish_yn  CHAR(1)        NOT NULL CONSTRAINT DF_Products_AntiTarnish DEFAULT ('N'),   -- ticked by hand: showcased on the website / shop
    pr_cod_yn           CHAR(1)        NOT NULL CONSTRAINT DF_Products_Cod DEFAULT ('Y'),   -- cash on delivery allowed
    pr_return_days      INT            NOT NULL CONSTRAINT DF_Products_Return DEFAULT (0),   -- 0 = not returnable
    pr_seo_title        NVARCHAR(150)  NULL,
    pr_seo_description  NVARCHAR(300)  NULL,
    pr_active_yn        CHAR(1)        NOT NULL CONSTRAINT DF_Products_Active DEFAULT ('Y'),
    pr_cre_by           INT            NULL,
    pr_cre_date         DATETIME       NOT NULL CONSTRAINT DF_Products_CreDate DEFAULT (dbo.GetGulfTime()),
    pr_upd_by           INT            NULL,
    pr_upd_date         DATETIME       NULL,
    CONSTRAINT UQ_Products_Code UNIQUE (pr_code),
    CONSTRAINT UQ_Products_Slug UNIQUE (pr_slug)
);
GO
-- Dec 2026: anti-tarnish jewellery tick (set by hand in ERP Catalog > Products; not known in Qbizo)
IF COL_LENGTH('dbo.Products', 'pr_anti_tarnish_yn') IS NULL
    ALTER TABLE dbo.Products ADD pr_anti_tarnish_yn CHAR(1) NOT NULL CONSTRAINT DF_Products_AntiTarnish DEFAULT ('N');
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_Products_Category')
    CREATE INDEX IX_Products_Category ON dbo.Products (pr_category, pr_active_yn, pr_show_online_yn);
GO

IF OBJECT_ID('dbo.ProductVariants', 'U') IS NULL
CREATE TABLE dbo.ProductVariants
(
    pv_id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ProductVariants PRIMARY KEY,
    pv_product     INT            NOT NULL CONSTRAINT FK_ProductVariants_Product REFERENCES dbo.Products (pr_id),
    pv_sku         NVARCHAR(40)   NOT NULL,
    pv_barcode     NVARCHAR(40)   NULL,
    pv_name        NVARCHAR(150)  NULL,           -- "Red / M" (built from the attribute values)
    pv_mrp         DECIMAL(14,2)  NULL,           -- shown struck through when above price
    pv_price       DECIMAL(14,2)  NOT NULL CONSTRAINT DF_ProductVariants_Price DEFAULT (0),   -- selling price incl. GST
    pv_cost        DECIMAL(14,2)  NULL,
    pv_stock       DECIMAL(12,2)  NOT NULL CONSTRAINT DF_ProductVariants_Stock DEFAULT (0),   -- = SUM(StockLedger.stl_qty)
    pv_low_stock   DECIMAL(12,2)  NULL,           -- reorder / low-stock alert level
    pv_weight_g    INT            NULL,           -- overrides pr_weight_g
    pv_is_default_yn CHAR(1)      NOT NULL CONSTRAINT DF_ProductVariants_Default DEFAULT ('N'),
    pv_sort        INT            NOT NULL CONSTRAINT DF_ProductVariants_Sort DEFAULT (0),
    pv_active_yn   CHAR(1)        NOT NULL CONSTRAINT DF_ProductVariants_Active DEFAULT ('Y'),
    pv_cre_by      INT            NULL,
    pv_cre_date    DATETIME       NOT NULL CONSTRAINT DF_ProductVariants_CreDate DEFAULT (dbo.GetGulfTime()),
    CONSTRAINT UQ_ProductVariants_Sku UNIQUE (pv_sku)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ProductVariants_Product')
    CREATE INDEX IX_ProductVariants_Product ON dbo.ProductVariants (pv_product);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_ProductVariants_Barcode')
    CREATE UNIQUE INDEX UX_ProductVariants_Barcode ON dbo.ProductVariants (pv_barcode) WHERE pv_barcode IS NOT NULL;
GO

IF OBJECT_ID('dbo.ProductVariantAttributes', 'U') IS NULL
CREATE TABLE dbo.ProductVariantAttributes
(
    pva_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ProductVariantAttributes PRIMARY KEY,
    pva_variant   INT NOT NULL CONSTRAINT FK_PVA_Variant REFERENCES dbo.ProductVariants (pv_id),
    pva_attribute INT NOT NULL CONSTRAINT FK_PVA_Attribute REFERENCES dbo.Attributes (at_id),
    pva_value     INT NOT NULL CONSTRAINT FK_PVA_Value REFERENCES dbo.AttributeValues (av_id),
    CONSTRAINT UQ_PVA UNIQUE (pva_variant, pva_attribute)
);
GO

IF OBJECT_ID('dbo.ProductImages', 'U') IS NULL
CREATE TABLE dbo.ProductImages
(
    pi_id       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ProductImages PRIMARY KEY,
    pi_product  INT           NOT NULL CONSTRAINT FK_ProductImages_Product REFERENCES dbo.Products (pr_id),
    pi_variant  INT           NULL,               -- ProductVariants.pv_id: photo of one variant (colour)
    pi_file     VARCHAR(100)  NOT NULL,
    pi_alt      NVARCHAR(150) NULL,
    pi_sort     INT           NOT NULL CONSTRAINT DF_ProductImages_Sort DEFAULT (0)    -- lowest = main photo
);
GO
-- Added for Catalog > Products > Add from Qbizo (create_shop_qbizo_import.sql):
--   pi_credit     : credit for a photo taken from an open product database (CC BY-SA: shown on the shop), NULL for own photos
--   pv_qbizo_item : Qbizo ItemMaster.ItemID of the variant; price, MRP and stock follow Qbizo (one variant per Qbizo item)
IF COL_LENGTH('dbo.ProductImages', 'pi_credit') IS NULL ALTER TABLE dbo.ProductImages ADD pi_credit NVARCHAR(200) NULL;
IF COL_LENGTH('dbo.ProductVariants', 'pv_qbizo_item') IS NULL ALTER TABLE dbo.ProductVariants ADD pv_qbizo_item BIGINT NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_ProductVariants_Qbizo')
    CREATE UNIQUE INDEX UX_ProductVariants_Qbizo ON dbo.ProductVariants (pv_qbizo_item) WHERE pv_qbizo_item IS NOT NULL;
GO

-- Fixed product facts used as shop filters (Material: Brass, Gender: Women …)
IF OBJECT_ID('dbo.ProductSpecs', 'U') IS NULL
CREATE TABLE dbo.ProductSpecs
(
    ps_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ProductSpecs PRIMARY KEY,
    ps_product   INT NOT NULL CONSTRAINT FK_ProductSpecs_Product REFERENCES dbo.Products (pr_id),
    ps_attribute INT NOT NULL CONSTRAINT FK_ProductSpecs_Attribute REFERENCES dbo.Attributes (at_id),
    ps_value     INT NOT NULL CONSTRAINT FK_ProductSpecs_Value REFERENCES dbo.AttributeValues (av_id),
    CONSTRAINT UQ_ProductSpecs UNIQUE (ps_product, ps_attribute, ps_value)
);
GO

IF OBJECT_ID('dbo.StockLedger', 'U') IS NULL
CREATE TABLE dbo.StockLedger
(
    stl_id       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StockLedger PRIMARY KEY,
    stl_variant  INT            NOT NULL CONSTRAINT FK_StockLedger_Variant REFERENCES dbo.ProductVariants (pv_id),
    stl_date     DATETIME       NOT NULL CONSTRAINT DF_StockLedger_Date DEFAULT (dbo.GetGulfTime()),
    stl_qty      DECIMAL(12,2)  NOT NULL,          -- + in / - out
    stl_type     VARCHAR(20)    NOT NULL,          -- Opening, Adjustment, Online Order, Order Cancel, Purchase, Sale, Return
    stl_ref      NVARCHAR(50)   NULL,              -- order no. / document no.
    stl_balance  DECIMAL(12,2)  NOT NULL,          -- stock after this movement
    stl_remarks  NVARCHAR(300)  NULL,
    stl_cre_by   INT            NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_StockLedger_Variant')
    CREATE INDEX IX_StockLedger_Variant ON dbo.StockLedger (stl_variant, stl_date);
GO

/* ============================== Seed ============================== */
INSERT INTO dbo.MasterData (md_name, md_active_yn, md_type, md_cre_by, md_cre_date)
SELECT v.n, 'Y', 'Unit', 1, dbo.GetGulfTime()
FROM (VALUES ('Nos'), ('Set'), ('Pair'), ('Box'), ('ml'), ('g')) v(n)
WHERE NOT EXISTS (SELECT 1 FROM dbo.MasterData WHERE md_type = 'Unit' AND md_name = v.n);
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Attributes)
BEGIN
    INSERT INTO dbo.Attributes (at_name, at_type, at_filterable_yn, at_sort, at_cre_by) VALUES
        (N'Colour', 'color', 'Y', 10, 1), (N'Size', 'text', 'Y', 20, 1), (N'Material', 'text', 'Y', 30, 1),
        (N'Plating', 'text', 'Y', 40, 1), (N'Volume', 'text', 'Y', 50, 1), (N'Shade', 'color', 'Y', 60, 1),
        (N'Gender', 'text', 'Y', 70, 1), (N'Occasion', 'text', 'Y', 80, 1);

    INSERT INTO dbo.AttributeValues (av_attribute, av_value, av_color, av_sort)
    SELECT a.at_id, v.val, v.col, v.so
    FROM dbo.Attributes a
    JOIN (VALUES
        (N'Colour', N'Gold', '#D4AF37', 10), (N'Colour', N'Silver', '#C0C0C0', 20), (N'Colour', N'Rose Gold', '#B76E79', 30),
        (N'Colour', N'Red', '#C0392B', 40), (N'Colour', N'Green', '#1E8449', 50), (N'Colour', N'Blue', '#2E86C1', 60),
        (N'Colour', N'Black', '#111111', 70), (N'Colour', N'White', '#FFFFFF', 80), (N'Colour', N'Multicolour', NULL, 90),
        (N'Size', N'Free Size', NULL, 10), (N'Size', N'2.4', NULL, 20), (N'Size', N'2.6', NULL, 30), (N'Size', N'2.8', NULL, 40),
        (N'Material', N'Brass', NULL, 10), (N'Material', N'Alloy', NULL, 20), (N'Material', N'Copper', NULL, 30), (N'Material', N'Silver', NULL, 40),
        (N'Plating', N'Gold Plated', NULL, 10), (N'Plating', N'Rhodium Plated', NULL, 20), (N'Plating', N'Oxidised', NULL, 30),
        (N'Volume', N'30 ml', NULL, 10), (N'Volume', N'50 ml', NULL, 20), (N'Volume', N'100 ml', NULL, 30),
        (N'Gender', N'Women', NULL, 10), (N'Gender', N'Men', NULL, 20), (N'Gender', N'Unisex', NULL, 30), (N'Gender', N'Kids', NULL, 40),
        (N'Occasion', N'Bridal', NULL, 10), (N'Occasion', N'Party', NULL, 20), (N'Occasion', N'Daily Wear', NULL, 30), (N'Occasion', N'Festive', NULL, 40)
    ) v(attr, val, col, so) ON v.attr = a.at_name;
END;
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Categories)
BEGIN
    DECLARE @top TABLE (n NVARCHAR(100), s VARCHAR(150), ic VARCHAR(30), so INT);
    INSERT INTO @top VALUES (N'Jewellery', 'jewellery', 'necklace', 10), (N'Cosmetics', 'cosmetics', 'lipstick', 20),
                            (N'Perfumes', 'perfumes', 'perfume', 30), (N'Gifts & Accessories', 'gifts-accessories', 'gift', 40);
    INSERT INTO dbo.Categories (cat_name, cat_slug, cat_icon, cat_sort, cat_cre_by) SELECT n, s, ic, so, 1 FROM @top;

    INSERT INTO dbo.Categories (cat_name, cat_slug, cat_parent, cat_icon, cat_sort, cat_cre_by)
    SELECT v.n, v.s, p.cat_id, v.ic, v.so, 1
    FROM (VALUES
        ('jewellery', N'Necklace Sets', 'necklace-sets', 'necklace', 10), ('jewellery', N'Earrings', 'earrings', 'gem', 20),
        ('jewellery', N'Bangles & Bracelets', 'bangles-bracelets', 'ring', 30), ('jewellery', N'Rings', 'rings', 'ring', 40),
        ('jewellery', N'Bridal Sets', 'bridal-sets', 'necklace', 50), ('jewellery', N'Hair Accessories', 'hair-accessories', 'star', 60),
        ('cosmetics', N'Lips', 'lips', 'lipstick', 10), ('cosmetics', N'Face', 'face', 'lipstick', 20),
        ('cosmetics', N'Eyes', 'eyes', 'lipstick', 30), ('cosmetics', N'Skin Care', 'skin-care', 'leaf', 40),
        ('perfumes', N'Perfumes', 'perfume-sprays', 'perfume', 10), ('perfumes', N'Attar', 'attar', 'perfume', 20),
        ('perfumes', N'Body Mist & Deo', 'body-mist-deo', 'perfume', 30),
        ('gifts-accessories', N'Gift Sets', 'gift-sets', 'gift', 10), ('gifts-accessories', N'Bags & Clutches', 'bags-clutches', 'bag', 20)
    ) v(parent, n, s, ic, so)
    JOIN dbo.Categories p ON p.cat_slug = v.parent;
END;
GO

/* ============================== Categories ============================== */
-- Tree order with full path ("Jewellery › Earrings") and level; product counts include sub-categories
CREATE OR ALTER PROCEDURE dbo.getCategories @active_only CHAR(1) = 'N'
AS
BEGIN
    SET NOCOUNT ON;
    ;WITH tree AS (
        SELECT c.cat_id, c.cat_parent, 0 AS lvl,
               CAST(c.cat_name AS NVARCHAR(1000)) AS cat_path,
               CAST(RIGHT('00000' + CAST(c.cat_sort AS VARCHAR(10)), 6) + '|' + CAST(c.cat_name AS NVARCHAR(100)) AS NVARCHAR(2000)) AS sort_key
        FROM dbo.Categories c WHERE c.cat_parent IS NULL
        UNION ALL
        SELECT c.cat_id, c.cat_parent, t.lvl + 1,
               CAST(t.cat_path + N' › ' + c.cat_name AS NVARCHAR(1000)),
               CAST(t.sort_key + '/' + RIGHT('00000' + CAST(c.cat_sort AS VARCHAR(10)), 6) + '|' + c.cat_name AS NVARCHAR(2000))
        FROM dbo.Categories c JOIN tree t ON c.cat_parent = t.cat_id
    ), sub AS (    -- every category with each of its descendants (including itself)
        SELECT cat_id AS root, cat_id FROM dbo.Categories
        UNION ALL
        SELECT s.root, c.cat_id FROM sub s JOIN dbo.Categories c ON c.cat_parent = s.cat_id
    )
    SELECT c.*, t.lvl AS cat_level, t.cat_path, p.cat_name AS cat_parent_name,
           (SELECT COUNT(*) FROM dbo.Categories k WHERE k.cat_parent = c.cat_id) AS cat_child_count,
           (SELECT COUNT(*) FROM sub s JOIN dbo.Products pr ON pr.pr_category = s.cat_id
             WHERE s.root = c.cat_id AND pr.pr_active_yn = 'Y') AS cat_product_count
    FROM dbo.Categories c
    JOIN tree t ON t.cat_id = c.cat_id
    LEFT JOIN dbo.Categories p ON p.cat_id = c.cat_parent
    WHERE @active_only <> 'Y' OR c.cat_active_yn = 'Y'
    ORDER BY t.sort_key
    OPTION (MAXRECURSION 50);
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateCategory @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @name NVARCHAR(100), @slug VARCHAR(150), @parent INT, @desc NVARCHAR(1000), @image VARCHAR(100),
            @icon VARCHAR(30), @sort INT, @online CHAR(1), @seo_t NVARCHAR(150), @seo_d NVARCHAR(300), @active CHAR(1);
    SELECT @id = ISNULL(cat_id, 0), @name = LTRIM(RTRIM(cat_name)), @slug = dbo.fn_slugify(ISNULL(NULLIF(LTRIM(RTRIM(cat_slug)), ''), cat_name)),
           @parent = NULLIF(cat_parent, 0), @desc = NULLIF(LTRIM(RTRIM(cat_description)), ''), @image = NULLIF(cat_image, ''),
           @icon = NULLIF(cat_icon, ''), @sort = ISNULL(cat_sort, 0), @online = CASE WHEN cat_show_online_yn = 'N' THEN 'N' ELSE 'Y' END,
           @seo_t = NULLIF(LTRIM(RTRIM(cat_seo_title)), ''), @seo_d = NULLIF(LTRIM(RTRIM(cat_seo_description)), ''),
           @active = CASE WHEN cat_active_yn = 'N' THEN 'N' ELSE 'Y' END
    FROM OPENJSON(@json) WITH (cat_id INT, cat_name NVARCHAR(100), cat_slug VARCHAR(150), cat_parent INT, cat_description NVARCHAR(1000),
         cat_image VARCHAR(100), cat_icon VARCHAR(30), cat_sort INT, cat_show_online_yn CHAR(1), cat_seo_title NVARCHAR(150),
         cat_seo_description NVARCHAR(300), cat_active_yn CHAR(1));

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Name is required' AS message; RETURN; END;
    IF @slug = '' SET @slug = 'category';
    IF @parent IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE cat_id = @parent)
    BEGIN SELECT 0 AS id, 'Parent category not found' AS message; RETURN; END;

    -- the parent may not be the category itself or one of its sub-categories
    IF @id > 0 AND @parent IS NOT NULL
    BEGIN
        DECLARE @walk INT = @parent, @guard INT = 0;
        WHILE @walk IS NOT NULL AND @guard < 60
        BEGIN
            IF @walk = @id BEGIN SELECT 0 AS id, 'A category cannot be placed under itself or its own sub-category' AS message; RETURN; END;
            SELECT @walk = cat_parent FROM dbo.Categories WHERE cat_id = @walk;
            SET @guard += 1;
        END;
    END;

    DECLARE @base VARCHAR(150) = @slug, @n INT = 2;
    WHILE EXISTS (SELECT 1 FROM dbo.Categories WHERE cat_slug = @slug AND cat_id <> @id) BEGIN SET @slug = @base + '-' + CAST(@n AS VARCHAR); SET @n += 1; END;

    IF @id > 0 AND EXISTS (SELECT 1 FROM dbo.Categories WHERE cat_id = @id)
    BEGIN
        UPDATE dbo.Categories SET cat_name = @name, cat_slug = @slug, cat_parent = @parent, cat_description = @desc, cat_image = @image,
               cat_icon = @icon, cat_sort = @sort, cat_show_online_yn = @online, cat_seo_title = @seo_t, cat_seo_description = @seo_d,
               cat_active_yn = @active, cat_upd_by = @user, cat_upd_date = dbo.GetGulfTime()
        WHERE cat_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        INSERT INTO dbo.Categories (cat_name, cat_slug, cat_parent, cat_description, cat_image, cat_icon, cat_sort, cat_show_online_yn,
                                    cat_seo_title, cat_seo_description, cat_active_yn, cat_cre_by)
        VALUES (@name, @slug, @parent, @desc, @image, @icon, @sort, @online, @seo_t, @seo_d, @active, @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteCategory @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.Categories WHERE cat_parent = @id)
    BEGIN SELECT 0 AS id, 'This category has sub-categories. Delete or move them first.' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.Products WHERE pr_category = @id)
    BEGIN SELECT 0 AS id, 'Products use this category. Move them first, or set it Inactive.' AS message; RETURN; END;
    DELETE FROM dbo.Categories WHERE cat_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Brands (Make) ============================== */
CREATE OR ALTER PROCEDURE dbo.getBrands @active_only CHAR(1) = 'N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.ma_id, m.ma_name, m.ma_slug, m.ma_logo, m.ma_description, m.ma_show_online_yn, m.ma_sort, m.ma_active_yn,
           (SELECT COUNT(*) FROM dbo.Products p WHERE p.pr_brand = m.ma_id AND p.pr_active_yn = 'Y') AS ma_product_count
    FROM dbo.Make m
    WHERE @active_only <> 'Y' OR m.ma_active_yn = 'Y'
    ORDER BY m.ma_sort, m.ma_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateBrand @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @name NVARCHAR(100), @slug VARCHAR(150), @logo VARCHAR(100), @desc NVARCHAR(500), @online CHAR(1), @sort INT, @active CHAR(1);
    SELECT @id = ISNULL(ma_id, 0), @name = LTRIM(RTRIM(ma_name)), @slug = dbo.fn_slugify(ISNULL(NULLIF(LTRIM(RTRIM(ma_slug)), ''), ma_name)),
           @logo = NULLIF(ma_logo, ''), @desc = NULLIF(LTRIM(RTRIM(ma_description)), ''),
           @online = CASE WHEN ma_show_online_yn = 'N' THEN 'N' ELSE 'Y' END, @sort = ISNULL(ma_sort, 0),
           @active = CASE WHEN ma_active_yn = 'N' THEN 'N' ELSE 'Y' END
    FROM OPENJSON(@json) WITH (ma_id INT, ma_name NVARCHAR(100), ma_slug VARCHAR(150), ma_logo VARCHAR(100), ma_description NVARCHAR(500),
         ma_show_online_yn CHAR(1), ma_sort INT, ma_active_yn CHAR(1));

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Name is required' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.Make WHERE ma_name = @name AND ma_id <> @id) BEGIN SELECT 0 AS id, 'This brand already exists' AS message; RETURN; END;
    IF @slug = '' SET @slug = 'brand';
    DECLARE @base VARCHAR(150) = @slug, @n INT = 2;
    WHILE EXISTS (SELECT 1 FROM dbo.Make WHERE ma_slug = @slug AND ma_id <> @id) BEGIN SET @slug = @base + '-' + CAST(@n AS VARCHAR); SET @n += 1; END;

    IF @id > 0 AND EXISTS (SELECT 1 FROM dbo.Make WHERE ma_id = @id)
    BEGIN
        UPDATE dbo.Make SET ma_name = @name, ma_slug = @slug, ma_logo = @logo, ma_description = @desc, ma_show_online_yn = @online,
               ma_sort = @sort, ma_active_yn = @active
        WHERE ma_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        INSERT INTO dbo.Make (ma_name, ma_slug, ma_logo, ma_description, ma_show_online_yn, ma_sort, ma_active_yn, ma_cre_by, ma_cre_date)
        VALUES (@name, @slug, @logo, @desc, @online, @sort, @active, @user, dbo.GetGulfTime());
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteBrand @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.Products WHERE pr_brand = @id)
    BEGIN SELECT 0 AS id, 'Products use this brand. Change them first, or set it Inactive.' AS message; RETURN; END;
    DELETE FROM dbo.Make WHERE ma_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Attributes ============================== */
CREATE OR ALTER PROCEDURE dbo.getAttributes @active_only CHAR(1) = 'N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.*,
           (SELECT COUNT(*) FROM dbo.AttributeValues v WHERE v.av_attribute = a.at_id) AS at_value_count
    FROM dbo.Attributes a
    WHERE @active_only <> 'Y' OR a.at_active_yn = 'Y'
    ORDER BY a.at_sort, a.at_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getAttributeValues @attribute INT = 0, @active_only CHAR(1) = 'N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT v.*, a.at_name AS av_attribute_name,
           (SELECT COUNT(*) FROM dbo.ProductVariantAttributes x WHERE x.pva_value = v.av_id)
         + (SELECT COUNT(*) FROM dbo.ProductSpecs s WHERE s.ps_value = v.av_id) AS av_used_count
    FROM dbo.AttributeValues v
    JOIN dbo.Attributes a ON a.at_id = v.av_attribute
    WHERE (@attribute = 0 OR v.av_attribute = @attribute)
      AND (@active_only <> 'Y' OR (v.av_active_yn = 'Y' AND a.at_active_yn = 'Y'))
    ORDER BY a.at_sort, a.at_name, v.av_sort, v.av_value;
END;
GO

-- @json = { at_id, at_name, at_type, at_filterable_yn, at_sort, at_active_yn,
--           values: [ { av_id, av_value, av_color, av_sort, av_active_yn } ] }   full list: missing values are removed (or hidden if used)
CREATE OR ALTER PROCEDURE dbo.createOrUpdateAttribute @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @id INT, @name NVARCHAR(60), @type VARCHAR(10), @filter CHAR(1), @sort INT, @active CHAR(1);
    SELECT @id = ISNULL(at_id, 0), @name = LTRIM(RTRIM(at_name)), @type = CASE WHEN at_type = 'color' THEN 'color' ELSE 'text' END,
           @filter = CASE WHEN at_filterable_yn = 'N' THEN 'N' ELSE 'Y' END, @sort = ISNULL(at_sort, 0),
           @active = CASE WHEN at_active_yn = 'N' THEN 'N' ELSE 'Y' END
    FROM OPENJSON(@json) WITH (at_id INT, at_name NVARCHAR(60), at_type VARCHAR(10), at_filterable_yn CHAR(1), at_sort INT, at_active_yn CHAR(1));

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Name is required' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.Attributes WHERE at_name = @name AND at_id <> @id) BEGIN SELECT 0 AS id, 'This attribute already exists' AS message; RETURN; END;

    DECLARE @vals TABLE (av_id INT, av_value NVARCHAR(60), av_color VARCHAR(7), av_sort INT, av_active_yn CHAR(1));
    INSERT INTO @vals
    SELECT ISNULL(av_id, 0), LTRIM(RTRIM(av_value)), NULLIF(av_color, ''), ISNULL(av_sort, 0), CASE WHEN av_active_yn = 'N' THEN 'N' ELSE 'Y' END
    FROM OPENJSON(@json, '$.values') WITH (av_id INT, av_value NVARCHAR(60), av_color VARCHAR(7), av_sort INT, av_active_yn CHAR(1))
    WHERE LTRIM(RTRIM(ISNULL(av_value, ''))) <> '';
    IF EXISTS (SELECT av_value FROM @vals GROUP BY av_value HAVING COUNT(*) > 1)
    BEGIN SELECT 0 AS id, 'The same value is listed twice' AS message; RETURN; END;

    BEGIN TRAN;
    IF @id > 0 AND EXISTS (SELECT 1 FROM dbo.Attributes WHERE at_id = @id)
        UPDATE dbo.Attributes SET at_name = @name, at_type = @type, at_filterable_yn = @filter, at_sort = @sort, at_active_yn = @active WHERE at_id = @id;
    ELSE
    BEGIN
        INSERT INTO dbo.Attributes (at_name, at_type, at_filterable_yn, at_sort, at_active_yn, at_cre_by) VALUES (@name, @type, @filter, @sort, @active, @user);
        SET @id = CAST(SCOPE_IDENTITY() AS INT);
    END;

    -- removed values: delete when unused, otherwise hide
    DELETE v FROM dbo.AttributeValues v
    WHERE v.av_attribute = @id AND v.av_id NOT IN (SELECT av_id FROM @vals)
      AND NOT EXISTS (SELECT 1 FROM dbo.ProductVariantAttributes x WHERE x.pva_value = v.av_id)
      AND NOT EXISTS (SELECT 1 FROM dbo.ProductSpecs s WHERE s.ps_value = v.av_id);
    UPDATE dbo.AttributeValues SET av_active_yn = 'N' WHERE av_attribute = @id AND av_id NOT IN (SELECT av_id FROM @vals);

    UPDATE v SET av_value = n.av_value, av_color = n.av_color, av_sort = n.av_sort, av_active_yn = n.av_active_yn
    FROM dbo.AttributeValues v JOIN @vals n ON n.av_id = v.av_id AND v.av_attribute = @id;

    INSERT INTO dbo.AttributeValues (av_attribute, av_value, av_color, av_sort, av_active_yn)
    SELECT @id, n.av_value, n.av_color, n.av_sort, n.av_active_yn FROM @vals n
    WHERE n.av_id = 0 AND NOT EXISTS (SELECT 1 FROM dbo.AttributeValues v WHERE v.av_attribute = @id AND v.av_value = n.av_value);
    COMMIT;

    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteAttribute @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.ProductVariantAttributes WHERE pva_attribute = @id) OR EXISTS (SELECT 1 FROM dbo.ProductSpecs WHERE ps_attribute = @id)
    BEGIN SELECT 0 AS id, 'Products use this attribute. Set it Inactive instead.' AS message; RETURN; END;
    DELETE FROM dbo.AttributeValues WHERE av_attribute = @id;
    DELETE FROM dbo.Attributes WHERE at_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Products ============================== */
-- List for the ERP grid (one row per product; price range and total stock over active variants)
CREATE OR ALTER PROCEDURE dbo.getProducts
    @category INT = 0, @brand INT = 0, @status VARCHAR(10) = '', @online VARCHAR(1) = '', @search NVARCHAR(100) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @q NVARCHAR(102) = '%' + LTRIM(RTRIM(ISNULL(@search, ''))) + '%';
    ;WITH sub AS (SELECT cat_id FROM dbo.Categories WHERE cat_id = @category
                  UNION ALL SELECT c.cat_id FROM dbo.Categories c JOIN sub s ON c.cat_parent = s.cat_id)
    SELECT p.pr_id, p.pr_code, p.pr_name, p.pr_slug, p.pr_category, p.pr_brand, p.pr_unit, p.pr_gst_rate, p.pr_hsn,
           p.pr_show_online_yn, p.pr_featured_yn, p.pr_new_arrival_yn, p.pr_anti_tarnish_yn, p.pr_active_yn, p.pr_cre_date, p.pr_upd_date,
           c.cat_name AS pr_category_name, m.ma_name AS pr_brand_name,
           v.variant_count AS pr_variant_count, v.min_price AS pr_min_price, v.max_price AS pr_max_price,
           v.total_stock AS pr_stock, v.low_count AS pr_low_stock_count, v.skus AS pr_skus,
           (SELECT TOP 1 i.pi_file FROM dbo.ProductImages i WHERE i.pi_product = p.pr_id ORDER BY i.pi_sort, i.pi_id) AS pr_image,
           (SELECT COUNT(*) FROM dbo.ProductImages i WHERE i.pi_product = p.pr_id) AS pr_image_count
    FROM dbo.Products p
    LEFT JOIN dbo.Categories c ON c.cat_id = p.pr_category
    LEFT JOIN dbo.Make m ON m.ma_id = p.pr_brand
    OUTER APPLY (
        SELECT COUNT(*) AS variant_count, MIN(pv.pv_price) AS min_price, MAX(pv.pv_price) AS max_price,
               ISNULL(SUM(pv.pv_stock), 0) AS total_stock,
               SUM(CASE WHEN pv.pv_low_stock IS NOT NULL AND pv.pv_stock <= pv.pv_low_stock THEN 1 ELSE 0 END) AS low_count,
               STRING_AGG(CAST(pv.pv_sku AS NVARCHAR(MAX)) + ISNULL(' ' + pv.pv_barcode, ''), ' ') AS skus
        FROM dbo.ProductVariants pv WHERE pv.pv_product = p.pr_id AND pv.pv_active_yn = 'Y'
    ) v
    WHERE (@category = 0 OR p.pr_category IN (SELECT cat_id FROM sub))
      AND (@brand = 0 OR p.pr_brand = @brand)
      AND (ISNULL(@status, '') = '' OR (@status = 'Active' AND p.pr_active_yn = 'Y') OR (@status = 'Inactive' AND p.pr_active_yn = 'N')
           OR (@status = 'LowStock' AND v.low_count > 0) OR (@status = 'NoStock' AND v.total_stock <= 0) OR (@status = 'NoPhoto'
               AND NOT EXISTS (SELECT 1 FROM dbo.ProductImages i WHERE i.pi_product = p.pr_id)))
      AND (ISNULL(@online, '') = '' OR p.pr_show_online_yn = @online)
      AND (@q = '%%' OR p.pr_name LIKE @q OR p.pr_code LIKE @q OR p.pr_tags LIKE @q OR v.skus LIKE @q)
    ORDER BY p.pr_name
    OPTION (MAXRECURSION 50);
END;
GO

CREATE OR ALTER PROCEDURE dbo.getProduct @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.*, c.cat_name AS pr_category_name, m.ma_name AS pr_brand_name
    FROM dbo.Products p
    LEFT JOIN dbo.Categories c ON c.cat_id = p.pr_category
    LEFT JOIN dbo.Make m ON m.ma_id = p.pr_brand
    WHERE p.pr_id = @id;
END;
GO

-- attrs = JSON array of value ids, attrs_text = "Red / M"
CREATE OR ALTER PROCEDURE dbo.getProductVariants @product INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT v.*,
           ISNULL((SELECT x.pva_value AS av_id FROM dbo.ProductVariantAttributes x JOIN dbo.Attributes a ON a.at_id = x.pva_attribute
                   WHERE x.pva_variant = v.pv_id ORDER BY a.at_sort FOR JSON PATH), '[]') AS pv_attrs_json
    FROM dbo.ProductVariants v
    WHERE v.pv_product = @product
    ORDER BY v.pv_sort, v.pv_id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getProductImages @product INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT * FROM dbo.ProductImages WHERE pi_product = @product ORDER BY pi_sort, pi_id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getProductSpecs @product INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT s.*, a.at_name AS ps_attribute_name, v.av_value AS ps_value_name
    FROM dbo.ProductSpecs s
    JOIN dbo.Attributes a ON a.at_id = s.ps_attribute
    JOIN dbo.AttributeValues v ON v.av_id = s.ps_value
    WHERE s.ps_product = @product
    ORDER BY a.at_sort, v.av_sort;
END;
GO

/*
  @json = { product fields…,
            variants: [ { pv_id, pv_sku, pv_barcode, pv_mrp, pv_price, pv_cost, pv_low_stock, pv_weight_g, pv_is_default_yn,
                          pv_sort, pv_active_yn, opening_stock, attrs: [av_id, …] } ],
            images:   [ { pi_id, pi_file, pi_alt, pi_variant_index (index in variants, -1 = whole product), pi_sort } ],
            specs:    [ av_id, … ] }
  Lists are complete: rows not sent are removed (variants with stock history are hidden instead of deleted).
  Stock is never set here, except opening_stock for a NEW variant (StockLedger 'Opening').
*/
CREATE OR ALTER PROCEDURE dbo.saveProduct @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF ISJSON(@json) <> 1 BEGIN SELECT 0 AS id, 'Invalid data' AS message; RETURN; END;

    DECLARE @id INT, @code NVARCHAR(30), @name NVARCHAR(200), @slug VARCHAR(150), @category INT, @brand INT;
    SELECT @id = ISNULL(pr_id, 0), @code = NULLIF(LTRIM(RTRIM(pr_code)), ''), @name = LTRIM(RTRIM(pr_name)),
           @slug = dbo.fn_slugify(ISNULL(NULLIF(LTRIM(RTRIM(pr_slug)), ''), pr_name)),
           @category = NULLIF(pr_category, 0), @brand = NULLIF(pr_brand, 0)
    FROM OPENJSON(@json) WITH (pr_id INT, pr_code NVARCHAR(30), pr_name NVARCHAR(200), pr_slug VARCHAR(150), pr_category INT, pr_brand INT);

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Product name is required' AS message; RETURN; END;
    IF @category IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE cat_id = @category)
    BEGIN SELECT 0 AS id, 'Please choose a category' AS message; RETURN; END;
    IF @brand IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Make WHERE ma_id = @brand) SET @brand = NULL;
    IF @id > 0 AND NOT EXISTS (SELECT 1 FROM dbo.Products WHERE pr_id = @id) BEGIN SELECT 0 AS id, 'Product not found' AS message; RETURN; END;

    -- variants
    DECLARE @v TABLE (idx INT, pv_id INT, pv_sku NVARCHAR(40), pv_barcode NVARCHAR(40), pv_mrp DECIMAL(14,2), pv_price DECIMAL(14,2),
                      pv_cost DECIMAL(14,2), pv_low_stock DECIMAL(12,2), pv_weight_g INT, pv_is_default_yn CHAR(1), pv_sort INT,
                      pv_active_yn CHAR(1), opening_stock DECIMAL(12,2), attrs NVARCHAR(MAX), new_id INT NULL);
    INSERT INTO @v (idx, pv_id, pv_sku, pv_barcode, pv_mrp, pv_price, pv_cost, pv_low_stock, pv_weight_g, pv_is_default_yn, pv_sort, pv_active_yn, opening_stock, attrs)
    SELECT CAST(j.[key] AS INT), ISNULL(x.pv_id, 0), NULLIF(LTRIM(RTRIM(x.pv_sku)), ''), NULLIF(LTRIM(RTRIM(x.pv_barcode)), ''),
           x.pv_mrp, ISNULL(x.pv_price, 0), x.pv_cost, x.pv_low_stock, x.pv_weight_g,
           CASE WHEN x.pv_is_default_yn = 'Y' THEN 'Y' ELSE 'N' END, ISNULL(x.pv_sort, CAST(j.[key] AS INT) * 10),
           CASE WHEN x.pv_active_yn = 'N' THEN 'N' ELSE 'Y' END, ISNULL(x.opening_stock, 0), x.attrs
    FROM OPENJSON(@json, '$.variants') j
    CROSS APPLY OPENJSON(j.value) WITH (pv_id INT, pv_sku NVARCHAR(40), pv_barcode NVARCHAR(40), pv_mrp DECIMAL(14,2), pv_price DECIMAL(14,2),
         pv_cost DECIMAL(14,2), pv_low_stock DECIMAL(12,2), pv_weight_g INT, pv_is_default_yn CHAR(1), pv_sort INT, pv_active_yn CHAR(1),
         opening_stock DECIMAL(12,2), attrs NVARCHAR(MAX) AS JSON) x;

    IF NOT EXISTS (SELECT 1 FROM @v) BEGIN SELECT 0 AS id, 'Add at least one variant (price / SKU)' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @v WHERE pv_price < 0 OR pv_mrp < 0 OR pv_cost < 0 OR opening_stock < 0)
    BEGIN SELECT 0 AS id, 'Prices and stock cannot be negative' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @v WHERE pv_id > 0 AND pv_id NOT IN (SELECT pv_id FROM dbo.ProductVariants WHERE pv_product = @id))
    BEGIN SELECT 0 AS id, 'A variant does not belong to this product' AS message; RETURN; END;
    IF EXISTS (SELECT pv_sku FROM @v WHERE pv_sku IS NOT NULL GROUP BY pv_sku HAVING COUNT(*) > 1)
        OR EXISTS (SELECT 1 FROM @v n JOIN dbo.ProductVariants pv ON pv.pv_sku = n.pv_sku AND pv.pv_id <> n.pv_id)
    BEGIN SELECT 0 AS id, 'SKU already used: ' + (SELECT TOP 1 n.pv_sku FROM @v n WHERE EXISTS (SELECT 1 FROM dbo.ProductVariants pv WHERE pv.pv_sku = n.pv_sku AND pv.pv_id <> n.pv_id)
                                                     OR n.pv_sku IN (SELECT pv_sku FROM @v GROUP BY pv_sku HAVING COUNT(*) > 1)) AS message; RETURN; END;
    IF EXISTS (SELECT pv_barcode FROM @v WHERE pv_barcode IS NOT NULL GROUP BY pv_barcode HAVING COUNT(*) > 1)
        OR EXISTS (SELECT 1 FROM @v n JOIN dbo.ProductVariants pv ON pv.pv_barcode = n.pv_barcode AND pv.pv_id <> n.pv_id)
    BEGIN SELECT 0 AS id, 'Barcode already used by another item' AS message; RETURN; END;

    DECLARE @va TABLE (idx INT, attr INT, val INT);
    INSERT INTO @va SELECT n.idx, av.av_attribute, av.av_id
    FROM @v n CROSS APPLY OPENJSON(ISNULL(n.attrs, '[]')) a JOIN dbo.AttributeValues av ON av.av_id = TRY_CAST(a.value AS INT);
    IF EXISTS (SELECT idx, attr FROM @va GROUP BY idx, attr HAVING COUNT(*) > 1)
    BEGIN SELECT 0 AS id, 'A variant has two values of the same attribute' AS message; RETURN; END;
    -- two variants with the same attribute combination
    IF (SELECT COUNT(*) FROM @v) > 1 AND EXISTS (
        SELECT k FROM (SELECT n.idx, ISNULL((SELECT STRING_AGG(CAST(val AS VARCHAR(12)), ',') WITHIN GROUP (ORDER BY attr) FROM @va a WHERE a.idx = n.idx), '') k FROM @v n) z
        GROUP BY k HAVING COUNT(*) > 1)
    BEGIN SELECT 0 AS id, 'Two variants have the same options. Give each variant different attribute values.' AS message; RETURN; END;

    BEGIN TRAN;

    IF @code IS NULL
        SELECT @code = CONCAT('PRD', RIGHT('00000' + CAST(ISNULL(MAX(pr_id), 0) + 1 AS VARCHAR(10)), 5)) FROM dbo.Products;
    WHILE EXISTS (SELECT 1 FROM dbo.Products WHERE pr_code = @code AND pr_id <> @id) SET @code = @code + 'A';
    IF @slug = '' SET @slug = 'product';
    DECLARE @base VARCHAR(150) = LEFT(@slug, 140), @n INT = 2;
    WHILE EXISTS (SELECT 1 FROM dbo.Products WHERE pr_slug = @slug AND pr_id <> @id) BEGIN SET @slug = @base + '-' + CAST(@n AS VARCHAR); SET @n += 1; END;

    ;WITH j AS (SELECT * FROM OPENJSON(@json) WITH (
        pr_unit NVARCHAR(20), pr_short_desc NVARCHAR(500), pr_description NVARCHAR(MAX), pr_tags NVARCHAR(400), pr_hsn VARCHAR(10),
        pr_gst_rate DECIMAL(5,2), pr_weight_g INT, pr_length_cm DECIMAL(6,1), pr_width_cm DECIMAL(6,1), pr_height_cm DECIMAL(6,1),
        pr_show_online_yn CHAR(1), pr_featured_yn CHAR(1), pr_new_arrival_yn CHAR(1), pr_anti_tarnish_yn CHAR(1), pr_cod_yn CHAR(1), pr_return_days INT,
        pr_seo_title NVARCHAR(150), pr_seo_description NVARCHAR(300), pr_active_yn CHAR(1)))
    MERGE dbo.Products AS t
    USING (SELECT * FROM j) AS s ON t.pr_id = @id
    WHEN MATCHED THEN UPDATE SET
        pr_code = @code, pr_name = @name, pr_slug = @slug, pr_category = @category, pr_brand = @brand,
        pr_unit = NULLIF(s.pr_unit, ''), pr_short_desc = NULLIF(LTRIM(RTRIM(s.pr_short_desc)), ''), pr_description = NULLIF(LTRIM(RTRIM(s.pr_description)), ''),
        pr_tags = NULLIF(LTRIM(RTRIM(s.pr_tags)), ''), pr_hsn = NULLIF(LTRIM(RTRIM(s.pr_hsn)), ''), pr_gst_rate = ISNULL(s.pr_gst_rate, 0),
        pr_weight_g = s.pr_weight_g, pr_length_cm = s.pr_length_cm, pr_width_cm = s.pr_width_cm, pr_height_cm = s.pr_height_cm,
        pr_show_online_yn = CASE WHEN s.pr_show_online_yn = 'Y' THEN 'Y' ELSE 'N' END, pr_featured_yn = CASE WHEN s.pr_featured_yn = 'Y' THEN 'Y' ELSE 'N' END,
        pr_new_arrival_yn = CASE WHEN s.pr_new_arrival_yn = 'Y' THEN 'Y' ELSE 'N' END, pr_cod_yn = CASE WHEN s.pr_cod_yn = 'N' THEN 'N' ELSE 'Y' END,
        pr_anti_tarnish_yn = CASE WHEN s.pr_anti_tarnish_yn = 'Y' THEN 'Y' ELSE 'N' END,
        pr_return_days = ISNULL(s.pr_return_days, 0), pr_seo_title = NULLIF(LTRIM(RTRIM(s.pr_seo_title)), ''),
        pr_seo_description = NULLIF(LTRIM(RTRIM(s.pr_seo_description)), ''), pr_active_yn = CASE WHEN s.pr_active_yn = 'N' THEN 'N' ELSE 'Y' END,
        pr_upd_by = @user, pr_upd_date = dbo.GetGulfTime()
    WHEN NOT MATCHED THEN INSERT
        (pr_code, pr_name, pr_slug, pr_category, pr_brand, pr_unit, pr_short_desc, pr_description, pr_tags, pr_hsn, pr_gst_rate,
         pr_weight_g, pr_length_cm, pr_width_cm, pr_height_cm, pr_show_online_yn, pr_featured_yn, pr_new_arrival_yn, pr_anti_tarnish_yn, pr_cod_yn,
         pr_return_days, pr_seo_title, pr_seo_description, pr_active_yn, pr_cre_by)
    VALUES (@code, @name, @slug, @category, @brand, NULLIF(s.pr_unit, ''), NULLIF(LTRIM(RTRIM(s.pr_short_desc)), ''), NULLIF(LTRIM(RTRIM(s.pr_description)), ''),
         NULLIF(LTRIM(RTRIM(s.pr_tags)), ''), NULLIF(LTRIM(RTRIM(s.pr_hsn)), ''), ISNULL(s.pr_gst_rate, 0),
         s.pr_weight_g, s.pr_length_cm, s.pr_width_cm, s.pr_height_cm,
         CASE WHEN s.pr_show_online_yn = 'Y' THEN 'Y' ELSE 'N' END, CASE WHEN s.pr_featured_yn = 'Y' THEN 'Y' ELSE 'N' END,
         CASE WHEN s.pr_new_arrival_yn = 'Y' THEN 'Y' ELSE 'N' END, CASE WHEN s.pr_anti_tarnish_yn = 'Y' THEN 'Y' ELSE 'N' END,
         CASE WHEN s.pr_cod_yn = 'N' THEN 'N' ELSE 'Y' END,
         ISNULL(s.pr_return_days, 0), NULLIF(LTRIM(RTRIM(s.pr_seo_title)), ''), NULLIF(LTRIM(RTRIM(s.pr_seo_description)), ''),
         CASE WHEN s.pr_active_yn = 'N' THEN 'N' ELSE 'Y' END, @user);
    IF @id = 0 SET @id = CAST(SCOPE_IDENTITY() AS INT);

    -- variants removed from the list: delete when they have no stock history / orders, otherwise hide
    DECLARE @gone TABLE (pv_id INT);
    INSERT INTO @gone SELECT pv_id FROM dbo.ProductVariants WHERE pv_product = @id AND pv_id NOT IN (SELECT pv_id FROM @v WHERE pv_id > 0);
    UPDATE dbo.ProductVariants SET pv_active_yn = 'N', pv_is_default_yn = 'N'
    WHERE pv_id IN (SELECT pv_id FROM @gone) AND EXISTS (SELECT 1 FROM dbo.StockLedger l WHERE l.stl_variant = pv_id AND l.stl_type <> 'Opening');
    DELETE FROM dbo.ProductImages WHERE pi_variant IN (SELECT g.pv_id FROM @gone g JOIN dbo.ProductVariants pv ON pv.pv_id = g.pv_id WHERE pv.pv_active_yn = 'Y');
    DELETE FROM dbo.StockLedger WHERE stl_variant IN (SELECT g.pv_id FROM @gone g JOIN dbo.ProductVariants pv ON pv.pv_id = g.pv_id WHERE pv.pv_active_yn = 'Y');
    DELETE FROM dbo.ProductVariantAttributes WHERE pva_variant IN (SELECT g.pv_id FROM @gone g JOIN dbo.ProductVariants pv ON pv.pv_id = g.pv_id WHERE pv.pv_active_yn = 'Y');
    DELETE pv FROM dbo.ProductVariants pv JOIN @gone g ON g.pv_id = pv.pv_id WHERE pv.pv_active_yn = 'Y';

    -- update existing
    UPDATE pv SET pv_sku = ISNULL(n.pv_sku, pv.pv_sku), pv_barcode = n.pv_barcode, pv_mrp = n.pv_mrp, pv_price = n.pv_price, pv_cost = n.pv_cost,
                  pv_low_stock = n.pv_low_stock, pv_weight_g = n.pv_weight_g, pv_is_default_yn = n.pv_is_default_yn, pv_sort = n.pv_sort,
                  pv_active_yn = n.pv_active_yn
    FROM dbo.ProductVariants pv JOIN @v n ON n.pv_id = pv.pv_id;
    UPDATE n SET new_id = n.pv_id FROM @v n WHERE n.pv_id > 0;

    -- insert new (SKU = product code + -n when blank)
    DECLARE @idx INT, @sku NVARCHAR(40), @k INT, @newId INT, @open DECIMAL(12,2);
    DECLARE cv CURSOR LOCAL FAST_FORWARD FOR SELECT idx, pv_sku, opening_stock FROM @v WHERE pv_id = 0 ORDER BY idx;
    OPEN cv; FETCH NEXT FROM cv INTO @idx, @sku, @open;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        IF @sku IS NULL
        BEGIN
            SET @k = (SELECT COUNT(*) FROM dbo.ProductVariants WHERE pv_product = @id) + 1;
            SET @sku = CONCAT(@code, '-', @k);
            WHILE EXISTS (SELECT 1 FROM dbo.ProductVariants WHERE pv_sku = @sku) OR EXISTS (SELECT 1 FROM @v WHERE pv_sku = @sku)
            BEGIN SET @k += 1; SET @sku = CONCAT(@code, '-', @k); END;
        END;
        INSERT INTO dbo.ProductVariants (pv_product, pv_sku, pv_barcode, pv_mrp, pv_price, pv_cost, pv_stock, pv_low_stock, pv_weight_g,
                                         pv_is_default_yn, pv_sort, pv_active_yn, pv_cre_by)
        SELECT @id, @sku, pv_barcode, pv_mrp, pv_price, pv_cost, 0, pv_low_stock, pv_weight_g, pv_is_default_yn, pv_sort, pv_active_yn, @user
        FROM @v WHERE idx = @idx;
        SET @newId = CAST(SCOPE_IDENTITY() AS INT);
        UPDATE @v SET new_id = @newId WHERE idx = @idx;
        IF @open > 0
        BEGIN
            UPDATE dbo.ProductVariants SET pv_stock = @open WHERE pv_id = @newId;
            INSERT INTO dbo.StockLedger (stl_variant, stl_qty, stl_type, stl_balance, stl_remarks, stl_cre_by)
            VALUES (@newId, @open, 'Opening', @open, N'Opening stock', @user);
        END;
        FETCH NEXT FROM cv INTO @idx, @sku, @open;
    END;
    CLOSE cv; DEALLOCATE cv;

    -- variant attributes (full replace) and names "Red / M"
    DELETE x FROM dbo.ProductVariantAttributes x JOIN @v n ON n.new_id = x.pva_variant;
    INSERT INTO dbo.ProductVariantAttributes (pva_variant, pva_attribute, pva_value)
    SELECT n.new_id, a.attr, a.val FROM @va a JOIN @v n ON n.idx = a.idx;
    UPDATE pv SET pv_name = (SELECT STRING_AGG(av.av_value, ' / ') WITHIN GROUP (ORDER BY at.at_sort, at.at_name)
                             FROM dbo.ProductVariantAttributes x
                             JOIN dbo.AttributeValues av ON av.av_id = x.pva_value
                             JOIN dbo.Attributes at ON at.at_id = x.pva_attribute
                             WHERE x.pva_variant = pv.pv_id)
    FROM dbo.ProductVariants pv WHERE pv.pv_product = @id;

    -- exactly one default (shown first in the shop)
    IF NOT EXISTS (SELECT 1 FROM dbo.ProductVariants WHERE pv_product = @id AND pv_is_default_yn = 'Y' AND pv_active_yn = 'Y')
        UPDATE dbo.ProductVariants SET pv_is_default_yn = 'Y'
        WHERE pv_id = (SELECT TOP 1 pv_id FROM dbo.ProductVariants WHERE pv_product = @id ORDER BY CASE WHEN pv_active_yn = 'Y' THEN 0 ELSE 1 END, pv_sort, pv_id);
    UPDATE dbo.ProductVariants SET pv_is_default_yn = 'N'
    WHERE pv_product = @id AND pv_is_default_yn = 'Y'
      AND pv_id <> (SELECT TOP 1 pv_id FROM dbo.ProductVariants WHERE pv_product = @id AND pv_is_default_yn = 'Y' ORDER BY CASE WHEN pv_active_yn = 'Y' THEN 0 ELSE 1 END, pv_sort, pv_id);

    -- images (full replace); a photo kept by file name keeps its credit (photos from open product databases)
    DECLARE @credits TABLE (pi_file VARCHAR(100), pi_credit NVARCHAR(200));
    INSERT INTO @credits SELECT pi_file, MAX(pi_credit) FROM dbo.ProductImages WHERE pi_product = @id AND pi_credit IS NOT NULL GROUP BY pi_file;
    DELETE FROM dbo.ProductImages WHERE pi_product = @id;
    INSERT INTO dbo.ProductImages (pi_product, pi_variant, pi_file, pi_alt, pi_sort, pi_credit)
    SELECT @id, n.new_id, i.pi_file, NULLIF(LTRIM(RTRIM(i.pi_alt)), ''), ISNULL(i.pi_sort, CAST(j.[key] AS INT)), c.pi_credit
    FROM OPENJSON(@json, '$.images') j
    CROSS APPLY OPENJSON(j.value) WITH (pi_file VARCHAR(100), pi_alt NVARCHAR(150), pi_variant_index INT, pi_sort INT) i
    LEFT JOIN @v n ON n.idx = i.pi_variant_index
    LEFT JOIN @credits c ON c.pi_file = i.pi_file
    WHERE ISNULL(i.pi_file, '') <> '';

    -- specs (full replace)
    DELETE FROM dbo.ProductSpecs WHERE ps_product = @id;
    INSERT INTO dbo.ProductSpecs (ps_product, ps_attribute, ps_value)
    SELECT DISTINCT @id, av.av_attribute, av.av_id
    FROM OPENJSON(@json, '$.specs') s JOIN dbo.AttributeValues av ON av.av_id = TRY_CAST(s.value AS INT);

    COMMIT;
    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteProduct @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS (SELECT 1 FROM dbo.StockLedger l JOIN dbo.ProductVariants v ON v.pv_id = l.stl_variant WHERE v.pv_product = @id AND l.stl_type <> 'Opening')
    BEGIN SELECT 0 AS id, 'This product has stock movements or orders. Set it Inactive instead.' AS message; RETURN; END;
    BEGIN TRAN;
    DELETE FROM dbo.ProductImages WHERE pi_product = @id;
    DELETE FROM dbo.ProductSpecs WHERE ps_product = @id;
    DELETE x FROM dbo.ProductVariantAttributes x JOIN dbo.ProductVariants v ON v.pv_id = x.pva_variant WHERE v.pv_product = @id;
    DELETE l FROM dbo.StockLedger l JOIN dbo.ProductVariants v ON v.pv_id = l.stl_variant WHERE v.pv_product = @id;
    DELETE FROM dbo.ProductVariants WHERE pv_product = @id;
    DELETE FROM dbo.Products WHERE pr_id = @id;
    DECLARE @n INT = @@ROWCOUNT;
    COMMIT;
    IF @n > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Stock ============================== */
-- The only way to change stock by hand. @qty is + (in) or - (out); stock may not go below zero.
CREATE OR ALTER PROCEDURE dbo.adjustStock @variant INT, @qty DECIMAL(12,2), @type VARCHAR(20), @remarks NVARCHAR(300), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF ISNULL(@qty, 0) = 0 BEGIN SELECT 0 AS id, 'Enter a quantity' AS message; RETURN; END;
    IF @type NOT IN ('Adjustment', 'Damage', 'Stock Count', 'Purchase', 'Return')
    BEGIN SELECT 0 AS id, 'Invalid adjustment type' AS message; RETURN; END;
    IF ISNULL(LTRIM(RTRIM(@remarks)), '') = '' BEGIN SELECT 0 AS id, 'Please give a reason' AS message; RETURN; END;

    BEGIN TRAN;
    DECLARE @bal DECIMAL(12,2);
    SELECT @bal = pv_stock FROM dbo.ProductVariants WITH (UPDLOCK, HOLDLOCK) WHERE pv_id = @variant;
    IF @bal IS NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Variant not found' AS message; RETURN; END;
    IF @bal + @qty < 0 BEGIN ROLLBACK; SELECT 0 AS id, CONCAT('Not enough stock (', CAST(@bal AS VARCHAR(20)), ' available)') AS message; RETURN; END;

    UPDATE dbo.ProductVariants SET pv_stock = @bal + @qty WHERE pv_id = @variant;
    INSERT INTO dbo.StockLedger (stl_variant, stl_qty, stl_type, stl_balance, stl_remarks, stl_cre_by)
    VALUES (@variant, @qty, @type, @bal + @qty, LTRIM(RTRIM(@remarks)), @user);
    DECLARE @lid INT = CAST(SCOPE_IDENTITY() AS INT);
    COMMIT;
    SELECT @lid AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getStockLedger @variant INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT l.*, u.u_username AS stl_cre_by_name
    FROM dbo.StockLedger l
    LEFT JOIN dbo.Users u ON u.u_id = l.stl_cre_by
    WHERE l.stl_variant = @variant
    ORDER BY l.stl_date DESC, l.stl_id DESC;
END;
GO

/* ============================== Menu: Catalog (Admin role 1) ============================== */
DECLARE @menuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Catalog' AND m_parrent = 0 AND m_type = 'Menu');
IF @menuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Catalog', '', 'fa-cubes', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @menuId = CAST(SCOPE_IDENTITY() AS INT);
END;
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @menuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @menuId, 1, dbo.GetGulfTime());

DECLARE @items TABLE (n NVARCHAR(50), l VARCHAR(50), s INT);
INSERT INTO @items VALUES ('Products', 'products', 1), ('Categories', 'categories', 2), ('Brands', 'brands', 3), ('Attributes', 'attributes', 4);

INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
SELECT i.n, i.l, '', @menuId, 'MenuItem', 1, dbo.GetGulfTime()
FROM @items i WHERE NOT EXISTS (SELECT 1 FROM dbo.Menus m WHERE m.m_link = i.l)
ORDER BY i.s;

INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m JOIN @items i ON i.l = m.m_link
WHERE NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO
