/*
    Shop website (mizarafancy.com) content managed from the ERP.
    Tables : WebSettings (key/value), WebSlides, WebCollections, WebProducts, WebEnquiries
    Admin  : WebsiteController  -> IWebsite -> WebsiteRepository   (pages: website-content, website-products, website-enquiries)
    Public : PublicController   (/api/Public/..., anonymous, read-only + contact form) used by mizara-website/js
    Write SPs take one JSON object (@json) + @user and return SELECT id, message.
    Safe to re-run. Run as UTF-8 (sqlcmd -f 65001): the seed text contains non-ASCII characters.
    Edit this file only with UTF-8-aware tools (Windows PowerShell 5.1 Get-Content/Set-Content corrupts it).
*/
SET NOCOUNT ON;
GO

/* ============================== Tables ============================== */
IF OBJECT_ID('dbo.WebSettings', 'U') IS NULL
CREATE TABLE dbo.WebSettings
(
    ws_key       VARCHAR(50)    NOT NULL CONSTRAINT PK_WebSettings PRIMARY KEY,
    ws_value     NVARCHAR(MAX)  NULL,
    ws_label     NVARCHAR(100)  NOT NULL,
    ws_group     VARCHAR(30)    NOT NULL,      -- General / Contact / Home / About / Contact Page
    ws_type      VARCHAR(20)    NOT NULL CONSTRAINT DF_WebSettings_Type DEFAULT ('text'),   -- text / textarea / url
    ws_hint      NVARCHAR(200)  NULL,
    ws_sort      INT            NOT NULL CONSTRAINT DF_WebSettings_Sort DEFAULT (0),
    ws_upd_by    INT            NULL,
    ws_upd_date  DATETIME       NULL
);
GO

IF OBJECT_ID('dbo.WebSlides', 'U') IS NULL
CREATE TABLE dbo.WebSlides
(
    sl_id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_WebSlides PRIMARY KEY,
    sl_eyebrow      NVARCHAR(80)   NULL,
    sl_title        NVARCHAR(150)  NOT NULL,
    sl_subtitle     NVARCHAR(400)  NULL,
    sl_button_text  NVARCHAR(50)   NULL,
    sl_button_link  NVARCHAR(300)  NULL,
    sl_image        VARCHAR(100)   NULL,       -- stored file name (website images folder)
    sl_sort         INT            NOT NULL CONSTRAINT DF_WebSlides_Sort DEFAULT (0),
    sl_active_yn    CHAR(1)        NOT NULL CONSTRAINT DF_WebSlides_Active DEFAULT ('Y'),
    sl_cre_by       INT            NULL,
    sl_cre_date     DATETIME       NOT NULL CONSTRAINT DF_WebSlides_CreDate DEFAULT (dbo.GetGulfTime())
);
GO

IF OBJECT_ID('dbo.WebCollections', 'U') IS NULL
CREATE TABLE dbo.WebCollections
(
    wc_id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_WebCollections PRIMARY KEY,
    wc_name         NVARCHAR(100)  NOT NULL,
    wc_slug         VARCHAR(100)   NOT NULL,   -- URL key: collections.html?c=<slug>
    wc_description  NVARCHAR(500)  NULL,
    wc_icon         VARCHAR(30)    NULL,       -- icon key drawn by the website (gem, necklace, lipstick, leaf, perfume, gift, ring, bag, star)
    wc_image        VARCHAR(100)   NULL,
    wc_sort         INT            NOT NULL CONSTRAINT DF_WebCollections_Sort DEFAULT (0),
    wc_active_yn    CHAR(1)        NOT NULL CONSTRAINT DF_WebCollections_Active DEFAULT ('Y'),
    wc_cre_by       INT            NULL,
    wc_cre_date     DATETIME       NOT NULL CONSTRAINT DF_WebCollections_CreDate DEFAULT (dbo.GetGulfTime()),
    CONSTRAINT UQ_WebCollections_Slug UNIQUE (wc_slug)
);
GO

IF OBJECT_ID('dbo.WebProducts', 'U') IS NULL
CREATE TABLE dbo.WebProducts
(
    wp_id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_WebProducts PRIMARY KEY,
    wp_collection   INT            NULL CONSTRAINT FK_WebProducts_Collection REFERENCES dbo.WebCollections (wc_id),
    wp_name         NVARCHAR(150)  NOT NULL,
    wp_description  NVARCHAR(1000) NULL,
    wp_price        DECIMAL(12,2)  NULL,       -- NULL = "Ask for price"
    wp_old_price    DECIMAL(12,2)  NULL,       -- shown struck through when higher than price
    wp_badge        NVARCHAR(30)   NULL,       -- New / Bestseller / Offer …
    wp_image        VARCHAR(100)   NULL,
    wp_featured_yn  CHAR(1)        NOT NULL CONSTRAINT DF_WebProducts_Featured DEFAULT ('N'),   -- shown on the home page
    wp_sort         INT            NOT NULL CONSTRAINT DF_WebProducts_Sort DEFAULT (0),
    wp_active_yn    CHAR(1)        NOT NULL CONSTRAINT DF_WebProducts_Active DEFAULT ('Y'),
    wp_cre_by       INT            NULL,
    wp_cre_date     DATETIME       NOT NULL CONSTRAINT DF_WebProducts_CreDate DEFAULT (dbo.GetGulfTime())
);
GO

-- Stock, colour options and the Qbizo link (added after the first release).
--   wp_stock      : units in stock shown on the site (NULL = not shown); filled from Qbizo for linked products
--   wp_colors     : JSON list [{"name":"Gold","hex":"#C9A227","image":"<file or empty>"}] (colour swatches; a colour photo replaces the main one)
--   wp_qbizo_item : Qbizo ItemMaster.ItemID; "Update from Qbizo" copies its selling price, MRP and stock
--   wp_synced     : when price / stock last came from Qbizo
IF COL_LENGTH('dbo.WebProducts', 'wp_stock') IS NULL ALTER TABLE dbo.WebProducts ADD wp_stock INT NULL;
IF COL_LENGTH('dbo.WebProducts', 'wp_colors') IS NULL ALTER TABLE dbo.WebProducts ADD wp_colors NVARCHAR(2000) NULL;
IF COL_LENGTH('dbo.WebProducts', 'wp_qbizo_item') IS NULL ALTER TABLE dbo.WebProducts ADD wp_qbizo_item BIGINT NULL;
IF COL_LENGTH('dbo.WebProducts', 'wp_synced') IS NULL ALTER TABLE dbo.WebProducts ADD wp_synced DATETIME NULL;
--   wp_brand        : brand shown on the card (from Qbizo, "GENERAL" = none)
--   wp_barcode      : EAN used to look up a product photo in the open product databases
--   wp_image_credit : credit for a photo taken from those databases (CC BY-SA: must be shown), NULL for own photos
IF COL_LENGTH('dbo.WebProducts', 'wp_brand') IS NULL ALTER TABLE dbo.WebProducts ADD wp_brand NVARCHAR(60) NULL;
IF COL_LENGTH('dbo.WebProducts', 'wp_barcode') IS NULL ALTER TABLE dbo.WebProducts ADD wp_barcode VARCHAR(30) NULL;
IF COL_LENGTH('dbo.WebProducts', 'wp_image_credit') IS NULL ALTER TABLE dbo.WebProducts ADD wp_image_credit NVARCHAR(200) NULL;
GO

IF OBJECT_ID('dbo.WebEnquiries', 'U') IS NULL
CREATE TABLE dbo.WebEnquiries
(
    we_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_WebEnquiries PRIMARY KEY,
    we_name      NVARCHAR(100)  NOT NULL,
    we_phone     NVARCHAR(30)   NULL,
    we_email     NVARCHAR(150)  NULL,
    we_subject   NVARCHAR(150)  NULL,
    we_message   NVARCHAR(2000) NOT NULL,
    we_product   INT            NULL,          -- WebProducts.wp_id when sent from a product
    we_status    VARCHAR(10)    NOT NULL CONSTRAINT DF_WebEnquiries_Status DEFAULT ('New')
                                CONSTRAINT CK_WebEnquiries_Status CHECK (we_status IN ('New', 'Replied', 'Closed')),
    we_notes     NVARCHAR(1000) NULL,          -- staff notes
    we_ip        VARCHAR(45)    NULL,
    we_cre_date  DATETIME       NOT NULL CONSTRAINT DF_WebEnquiries_CreDate DEFAULT (dbo.GetGulfTime()),
    we_upd_by    INT            NULL,
    we_upd_date  DATETIME       NULL
);
GO

/* ============================== Settings seed ============================== */
MERGE dbo.WebSettings AS t
USING (VALUES
 ('shop_name',        N'Mizara',                                   N'Shop name',                 'General',      'text',     NULL, 10),
 ('tagline',          N'Jewellery · Cosmetics · Perfumes',          N'Tagline',                   'General',      'text',     NULL, 20),
 ('since_year',       N'2024',                                     N'Year the shop opened',      'General',      'text',     NULL, 30),
 ('announcement',     N'',                                         N'Announcement bar',          'General',      'text',     N'Short message shown above the menu on every page (blank = hidden)', 40),
 ('meta_description', N'Mizara – fashion & bridal jewellery, cosmetics and perfumes. Visit our store or message us on WhatsApp.', N'Search engine description', 'SEO', 'textarea', N'Shown under the title in Google results. About 150 characters.', 20),
 ('seo_title',        N'Mizara – Jewellery, Cosmetics & Perfumes', N'Home page title',      'SEO',          'text',     N'Browser tab and Google result title for the home page. Add your town, e.g. "… in Manjeri".', 10),
 ('seo_city',         N'',                                         N'Town / city',               'SEO',          'text',     N'Added to page titles, e.g. "Collections – Mizara, Manjeri" (blank = none)', 30),
 ('site_url',         N'https://mizarafancy.com',                  N'Website address',           'SEO',          'url',      N'Used in the sitemap and share links', 40),
 ('currency_code',    N'INR',                                      N'Currency code',             'SEO',          'text',     N'INR, AED … (for Google product data)', 50),
 ('currency_symbol',  N'₹',                                        N'Currency symbol',           'SEO',          'text',     N'Shown before prices, e.g. ₹ or AED', 60),

 ('phone',            N'+971 50 000 0000',                         N'Phone',                     'Contact',      'text',     N'Shown and dialled as typed', 10),
 ('whatsapp',         N'971500000000',                             N'WhatsApp number',           'Contact',      'text',     N'Digits only, with country code', 20),
 ('email',            N'hello@mizarafancy.com',                    N'Email',                     'Contact',      'text',     NULL, 30),
 ('address',          N'Shop No. 00, Example Street, City',        N'Address',                   'Contact',      'textarea', NULL, 40),
 ('map_query',        N'Mizara Fancy',                             N'Google Maps search',        'Contact',      'text',     N'Shop name + area, as you would type it in Google Maps', 50),
 ('hours',            N'Saturday – Thursday | 10:00 AM – 10:00 PM' + CHAR(10) + N'Friday | 4:00 PM – 10:00 PM',
                                                                   N'Opening hours',             'Contact',      'textarea', N'One line per row:  Days | Time', 60),
 ('instagram',        N'',                                         N'Instagram link',            'Contact',      'url',      N'Full profile URL (blank = hidden)', 70),
 ('facebook',         N'',                                         N'Facebook link',             'Contact',      'url',      N'Full page URL (blank = hidden)', 80),
 ('tiktok',           N'',                                         N'TikTok link',               'Contact',      'url',      N'Full profile URL (blank = hidden)', 90),

 ('home_collections_title', N'Our Collections',                    N'Collections heading',       'Home',         'text',     NULL, 10),
 ('home_collections_text',  N'Visit the shop to see the full range – new pieces arrive all the time.', N'Collections intro', 'Home', 'textarea', NULL, 20),
 ('home_featured_title',    N'Trending at Mizara',                 N'Featured products heading', 'Home',         'text',     NULL, 30),
 ('why_points',       N'One stop for every look | Jewellery, makeup and fragrance together – match your whole outfit in one visit.' + CHAR(10) +
                      N'Friendly expert advice | Our team helps you choose shades, sets and scents that suit you.' + CHAR(10) +
                      N'Bridal orders welcome | Planning a wedding? Tell us your outfit and budget and we''ll put sets aside for you.' + CHAR(10) +
                      N'Order on WhatsApp | Send us a message to check stock, reserve an item or ask for photos.',
                                                                   N'Why Mizara points',         'Home',         'textarea', N'One line per point:  Title | Text', 40),

 ('about_title',      N'Your neighbourhood destination for everything beautiful', N'About heading', 'About',  'text',     NULL, 10),
 ('about_text',       N'Mizara is a fancy store bringing together jewellery, cosmetics and perfumes under one roof. Whether you''re dressing up for a wedding, choosing a gift, or treating yourself, our team helps you find something you''ll love.' + CHAR(10) + CHAR(10) +
                      N'We handpick fashion and bridal jewellery, stock trusted makeup and skin-care brands, and keep a wide range of perfumes and attars – all at honest prices, with the warm, personal service our customers come back for.',
                                                                   N'About text',                'About',        'textarea', N'Blank line between paragraphs', 20),
 ('about_promise',    N'Quality you can trust | Every piece is checked before it reaches the shelf.' + CHAR(10) +
                      N'Honest prices | Fair, clear pricing on every item.' + CHAR(10) +
                      N'Warm service | We take time to help you find the right fit, shade or scent.',
                                                                   N'Our promise',               'About',        'textarea', N'One line per point:  Title | Text', 30),

 ('contact_title',    N'Have a question or looking for something special?', N'Contact heading', 'Contact Page', 'text', NULL, 10),
 ('contact_text',     N'Message us – we usually reply within the hour during opening times.', N'Contact intro', 'Contact Page', 'textarea', NULL, 20)
) AS s (k, v, l, g, ty, h, so)
ON t.ws_key = s.k
WHEN NOT MATCHED THEN
    INSERT (ws_key, ws_value, ws_label, ws_group, ws_type, ws_hint, ws_sort) VALUES (s.k, s.v, s.l, s.g, s.ty, s.h, s.so)
WHEN MATCHED THEN   -- keep the user's value, refresh the description
    UPDATE SET ws_label = s.l, ws_group = s.g, ws_type = s.ty, ws_hint = s.h, ws_sort = s.so;
GO

/* ============================== Starter content (only when empty) ============================== */
IF NOT EXISTS (SELECT 1 FROM dbo.WebSlides)
INSERT INTO dbo.WebSlides (sl_eyebrow, sl_title, sl_subtitle, sl_button_text, sl_button_link, sl_sort) VALUES
 (N'Fashion & Bridal Jewellery', N'Sparkle for every occasion',     N'Necklace sets, earrings, bangles and rings – from everyday elegance to your big day.',  N'See collections', N'collections.html', 10),
 (N'Cosmetics & Skin Care',      N'Beauty that feels like you',     N'Trusted makeup and skin-care brands, with friendly advice to find your perfect shade.', N'Shop cosmetics',  N'collections.html?c=makeup', 20),
 (N'Perfumes & Gifts',           N'A signature scent, a perfect gift', N'Perfumes, attars and beautifully wrapped gift sets for the people you love.',      N'Visit us',        N'contact.html', 30);
GO

IF NOT EXISTS (SELECT 1 FROM dbo.WebCollections)
INSERT INTO dbo.WebCollections (wc_name, wc_slug, wc_description, wc_icon, wc_sort) VALUES
 (N'Fashion Jewellery',      'fashion-jewellery', N'Everyday and party earrings, chains, bracelets and rings in the latest designs.', 'gem',      10),
 (N'Bridal & Party Sets',    'bridal-sets',       N'Complete necklace sets, bangles and maang tikka for weddings and celebrations.',   'necklace', 20),
 (N'Makeup',                 'makeup',            N'Lipsticks, foundations, kajal and palettes from brands you trust.',                'lipstick', 30),
 (N'Skin & Personal Care',   'skin-care',         N'Creams, serums, cleansers and personal-care essentials.',                          'leaf',     40),
 (N'Perfumes & Attar',       'perfumes',          N'Perfumes, body mists and traditional attars for every taste.',                     'perfume',  50),
 (N'Gifts & Accessories',    'gifts',             N'Gift sets, hair accessories, bags and little treats, wrapped with care.',          'gift',     60);
GO

/* ============================== Settings SPs ============================== */
CREATE OR ALTER PROCEDURE dbo.getWebSettings
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ws_key, ws_value, ws_label, ws_group, ws_type, ws_hint, ws_sort, ws_upd_date
    FROM dbo.WebSettings
    ORDER BY CASE ws_group WHEN 'General' THEN 1 WHEN 'Contact' THEN 2 WHEN 'Home' THEN 3 WHEN 'About' THEN 4 WHEN 'Contact Page' THEN 5 WHEN 'SEO' THEN 6 ELSE 7 END, ws_sort;
END;
GO

-- @json = [{"ws_key":"phone","ws_value":"..."}, …]  (only existing keys are updated)
CREATE OR ALTER PROCEDURE dbo.saveWebSettings @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF ISJSON(@json) <> 1 BEGIN SELECT 0 AS id, 'Invalid data' AS message; RETURN; END;

    UPDATE t SET ws_value = LTRIM(RTRIM(ISNULL(j.ws_value, ''))), ws_upd_by = @user, ws_upd_date = dbo.GetGulfTime()
    FROM dbo.WebSettings t
    JOIN OPENJSON(@json) WITH (ws_key VARCHAR(50), ws_value NVARCHAR(MAX)) j ON j.ws_key = t.ws_key
    WHERE ISNULL(t.ws_value, '') <> LTRIM(RTRIM(ISNULL(j.ws_value, '')));

    SELECT 1 AS id, 'Success' AS message;
END;
GO

/* ============================== Slides ============================== */
CREATE OR ALTER PROCEDURE dbo.getWebSlides @active_only CHAR(1) = 'N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT * FROM dbo.WebSlides
    WHERE @active_only <> 'Y' OR sl_active_yn = 'Y'
    ORDER BY sl_sort, sl_id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateWebSlide @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @eyebrow NVARCHAR(80), @title NVARCHAR(150), @subtitle NVARCHAR(400), @btn NVARCHAR(50),
            @link NVARCHAR(300), @image VARCHAR(100), @sort INT, @active CHAR(1);
    SELECT @id = ISNULL(sl_id, 0), @eyebrow = NULLIF(LTRIM(RTRIM(sl_eyebrow)), ''), @title = LTRIM(RTRIM(sl_title)),
           @subtitle = NULLIF(LTRIM(RTRIM(sl_subtitle)), ''), @btn = NULLIF(LTRIM(RTRIM(sl_button_text)), ''),
           @link = NULLIF(LTRIM(RTRIM(sl_button_link)), ''), @image = NULLIF(sl_image, ''),
           @sort = ISNULL(sl_sort, 0), @active = CASE WHEN sl_active_yn = 'N' THEN 'N' ELSE 'Y' END
    FROM OPENJSON(@json) WITH (sl_id INT, sl_eyebrow NVARCHAR(80), sl_title NVARCHAR(150), sl_subtitle NVARCHAR(400),
         sl_button_text NVARCHAR(50), sl_button_link NVARCHAR(300), sl_image VARCHAR(100), sl_sort INT, sl_active_yn CHAR(1));

    IF ISNULL(@title, '') = '' BEGIN SELECT 0 AS id, 'Title is required' AS message; RETURN; END;

    IF @id > 0 AND EXISTS (SELECT 1 FROM dbo.WebSlides WHERE sl_id = @id)
    BEGIN
        UPDATE dbo.WebSlides SET sl_eyebrow = @eyebrow, sl_title = @title, sl_subtitle = @subtitle, sl_button_text = @btn,
               sl_button_link = @link, sl_image = @image, sl_sort = @sort, sl_active_yn = @active
        WHERE sl_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        INSERT INTO dbo.WebSlides (sl_eyebrow, sl_title, sl_subtitle, sl_button_text, sl_button_link, sl_image, sl_sort, sl_active_yn, sl_cre_by)
        VALUES (@eyebrow, @title, @subtitle, @btn, @link, @image, @sort, @active, @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteWebSlide @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM dbo.WebSlides WHERE sl_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Collections ============================== */
CREATE OR ALTER PROCEDURE dbo.getWebCollections @active_only CHAR(1) = 'N'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT c.*,
           (SELECT COUNT(*) FROM dbo.WebProducts p WHERE p.wp_collection = c.wc_id AND p.wp_active_yn = 'Y') AS wc_product_count
    FROM dbo.WebCollections c
    WHERE @active_only <> 'Y' OR c.wc_active_yn = 'Y'
    ORDER BY c.wc_sort, c.wc_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateWebCollection @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @name NVARCHAR(100), @slug VARCHAR(100), @desc NVARCHAR(500), @icon VARCHAR(30),
            @image VARCHAR(100), @sort INT, @active CHAR(1);
    SELECT @id = ISNULL(wc_id, 0), @name = LTRIM(RTRIM(wc_name)), @slug = LOWER(LTRIM(RTRIM(ISNULL(wc_slug, '')))),
           @desc = NULLIF(LTRIM(RTRIM(wc_description)), ''), @icon = NULLIF(wc_icon, ''), @image = NULLIF(wc_image, ''),
           @sort = ISNULL(wc_sort, 0), @active = CASE WHEN wc_active_yn = 'N' THEN 'N' ELSE 'Y' END
    FROM OPENJSON(@json) WITH (wc_id INT, wc_name NVARCHAR(100), wc_slug VARCHAR(100), wc_description NVARCHAR(500),
         wc_icon VARCHAR(30), wc_image VARCHAR(100), wc_sort INT, wc_active_yn CHAR(1));

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Name is required' AS message; RETURN; END;

    -- slug: lower-case letters, digits and dashes (built from the name when blank)
    IF @slug = '' SET @slug = LOWER(@name);
    DECLARE @clean VARCHAR(100) = '', @i INT = 1, @ch CHAR(1);
    WHILE @i <= LEN(@slug)
    BEGIN
        SET @ch = SUBSTRING(@slug, @i, 1);
        SET @clean += CASE WHEN @ch LIKE '[a-z0-9]' THEN @ch WHEN RIGHT(@clean, 1) = '-' OR @clean = '' THEN '' ELSE '-' END;
        SET @i += 1;
    END;
    SET @slug = CASE WHEN RIGHT(@clean, 1) = '-' THEN LEFT(@clean, LEN(@clean) - 1) ELSE @clean END;
    IF @slug = '' SET @slug = 'collection';
    WHILE EXISTS (SELECT 1 FROM dbo.WebCollections WHERE wc_slug = @slug AND wc_id <> @id) SET @slug = @slug + '-2';

    IF @id > 0 AND EXISTS (SELECT 1 FROM dbo.WebCollections WHERE wc_id = @id)
    BEGIN
        UPDATE dbo.WebCollections SET wc_name = @name, wc_slug = @slug, wc_description = @desc, wc_icon = @icon,
               wc_image = @image, wc_sort = @sort, wc_active_yn = @active
        WHERE wc_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        INSERT INTO dbo.WebCollections (wc_name, wc_slug, wc_description, wc_icon, wc_image, wc_sort, wc_active_yn, wc_cre_by)
        VALUES (@name, @slug, @desc, @icon, @image, @sort, @active, @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteWebCollection @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.WebProducts WHERE wp_collection = @id)
    BEGIN SELECT 0 AS id, 'This collection has products. Move or delete them first, or untick Active to hide it.' AS message; RETURN; END;
    DELETE FROM dbo.WebCollections WHERE wc_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Products ============================== */
-- @collection 0 = all; @collection_slug filters by slug (website); @featured 'Y' = home page items only
CREATE OR ALTER PROCEDURE dbo.getWebProducts
    @collection INT = 0, @active_only CHAR(1) = 'N', @featured CHAR(1) = 'N', @collection_slug VARCHAR(100) = ''
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.*, c.wc_name AS wp_collection_name, c.wc_slug AS wp_collection_slug
    FROM dbo.WebProducts p
    LEFT JOIN dbo.WebCollections c ON c.wc_id = p.wp_collection
    WHERE (@collection = 0 OR p.wp_collection = @collection)
      AND (ISNULL(@collection_slug, '') = '' OR c.wc_slug = @collection_slug)
      AND (@active_only <> 'Y' OR (p.wp_active_yn = 'Y' AND ISNULL(c.wc_active_yn, 'Y') = 'Y'))
      AND (@featured <> 'Y' OR p.wp_featured_yn = 'Y')
    ORDER BY ISNULL(c.wc_sort, 9999), p.wp_sort, p.wp_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateWebProduct @json NVARCHAR(MAX), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @collection INT, @name NVARCHAR(150), @desc NVARCHAR(1000), @price DECIMAL(12,2), @old DECIMAL(12,2),
            @badge NVARCHAR(30), @image VARCHAR(100), @featured CHAR(1), @sort INT, @active CHAR(1),
            @stock INT, @colors NVARCHAR(2000), @qbizo BIGINT, @brand NVARCHAR(60), @barcode VARCHAR(30), @credit NVARCHAR(200);
    SELECT @id = ISNULL(wp_id, 0), @collection = NULLIF(wp_collection, 0), @name = LTRIM(RTRIM(wp_name)),
           @desc = NULLIF(LTRIM(RTRIM(wp_description)), ''), @price = wp_price, @old = wp_old_price,
           @badge = NULLIF(LTRIM(RTRIM(wp_badge)), ''), @image = NULLIF(wp_image, ''),
           @featured = CASE WHEN wp_featured_yn = 'Y' THEN 'Y' ELSE 'N' END, @sort = ISNULL(wp_sort, 0),
           @active = CASE WHEN wp_active_yn = 'N' THEN 'N' ELSE 'Y' END,
           @stock = wp_stock, @colors = NULLIF(LTRIM(RTRIM(wp_colors)), ''), @qbizo = NULLIF(wp_qbizo_item, 0),
           @brand = NULLIF(LTRIM(RTRIM(wp_brand)), ''), @barcode = NULLIF(LTRIM(RTRIM(wp_barcode)), ''),
           @credit = NULLIF(LTRIM(RTRIM(wp_image_credit)), '')
    FROM OPENJSON(@json) WITH (wp_id INT, wp_collection INT, wp_name NVARCHAR(150), wp_description NVARCHAR(1000),
         wp_price DECIMAL(12,2), wp_old_price DECIMAL(12,2), wp_badge NVARCHAR(30), wp_image VARCHAR(100),
         wp_featured_yn CHAR(1), wp_sort INT, wp_active_yn CHAR(1), wp_stock INT, wp_colors NVARCHAR(2000), wp_qbizo_item BIGINT,
         wp_brand NVARCHAR(60), wp_barcode VARCHAR(30), wp_image_credit NVARCHAR(200));
    IF @colors = '[]' SET @colors = NULL;
    IF @brand = N'GENERAL' SET @brand = NULL;
    IF @image IS NULL SET @credit = NULL;

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Name is required' AS message; RETURN; END;
    IF @collection IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.WebCollections WHERE wc_id = @collection)
    BEGIN SELECT 0 AS id, 'Please choose a collection' AS message; RETURN; END;
    IF @price < 0 OR @old < 0 BEGIN SELECT 0 AS id, 'Price cannot be negative' AS message; RETURN; END;
    IF @stock < 0 SET @stock = 0;
    IF @colors IS NOT NULL AND ISJSON(@colors) = 0 BEGIN SELECT 0 AS id, 'Colour list is not valid' AS message; RETURN; END;
    IF @qbizo IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.WebProducts WHERE wp_qbizo_item = @qbizo AND wp_id <> ISNULL(@id, 0))
    BEGIN
        SELECT 0 AS id, CONCAT('This Qbizo item is already on the website: ', (SELECT TOP 1 wp_name FROM dbo.WebProducts WHERE wp_qbizo_item = @qbizo AND wp_id <> ISNULL(@id, 0))) AS message;
        RETURN;
    END;

    IF @id > 0 AND EXISTS (SELECT 1 FROM dbo.WebProducts WHERE wp_id = @id)
    BEGIN
        UPDATE dbo.WebProducts SET wp_collection = @collection, wp_name = @name, wp_description = @desc, wp_price = @price,
               wp_old_price = @old, wp_badge = @badge, wp_image = @image, wp_featured_yn = @featured, wp_sort = @sort,
               wp_active_yn = @active, wp_stock = @stock, wp_colors = @colors,
               wp_synced = CASE WHEN ISNULL(wp_qbizo_item, 0) = ISNULL(@qbizo, 0) THEN wp_synced END, wp_qbizo_item = @qbizo,
               wp_brand = @brand, wp_barcode = @barcode,
               wp_image_credit = CASE WHEN ISNULL(wp_image, '') = ISNULL(@image, '') THEN ISNULL(@credit, wp_image_credit) ELSE @credit END
        WHERE wp_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        INSERT INTO dbo.WebProducts (wp_collection, wp_name, wp_description, wp_price, wp_old_price, wp_badge, wp_image,
                                     wp_featured_yn, wp_sort, wp_active_yn, wp_stock, wp_colors, wp_qbizo_item, wp_brand, wp_barcode,
                                     wp_image_credit, wp_cre_by)
        VALUES (@collection, @name, @desc, @price, @old, @badge, @image, @featured, @sort, @active, @stock, @colors, @qbizo, @brand, @barcode,
                @credit, @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

/* Price / stock from Qbizo for linked products. @json = [{"item":123,"price":250.00,"mrp":299.00,"stock":7}]
   (the server reads Qbizo and calls this). Price = Qbizo selling price; old price = MRP when higher, else cleared. */
CREATE OR ALTER PROCEDURE dbo.setWebProductsFromQbizo @json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE p SET wp_price = CASE WHEN j.price > 0 THEN j.price ELSE p.wp_price END,
                 wp_old_price = CASE WHEN j.price > 0 THEN CASE WHEN j.mrp > j.price THEN j.mrp END ELSE p.wp_old_price END,
                 wp_stock = CASE WHEN j.stock < 0 THEN 0 ELSE CAST(FLOOR(j.stock) AS INT) END,
                 wp_synced = dbo.GetGulfTime()
    FROM dbo.WebProducts p
    JOIN OPENJSON(@json) WITH (item BIGINT, price DECIMAL(12,2), mrp DECIMAL(12,2), stock DECIMAL(18,3)) j ON j.item = p.wp_qbizo_item;
    SELECT @@ROWCOUNT AS id, CONCAT(@@ROWCOUNT, ' product(s) updated') AS message;
END;
GO

/* Photo found by the server (open product databases by barcode) for a product that has none yet. */
CREATE OR ALTER PROCEDURE dbo.setWebProductPhoto @id INT, @image VARCHAR(100), @credit NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.WebProducts SET wp_image = @image, wp_image_credit = NULLIF(@credit, N'') WHERE wp_id = @id;
    SELECT CASE WHEN @@ROWCOUNT > 0 THEN @id ELSE 0 END AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteWebProduct @id INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.WebEnquiries SET we_product = NULL WHERE we_product = @id;
    DELETE FROM dbo.WebProducts WHERE wp_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Enquiries (contact form) ============================== */
CREATE OR ALTER PROCEDURE dbo.getWebEnquiries @status VARCHAR(10) = '', @from_date DATE = NULL, @to_date DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.*, p.wp_name AS we_product_name, CONCAT(u.u_username, '') AS we_upd_by_name
    FROM dbo.WebEnquiries e
    LEFT JOIN dbo.WebProducts p ON p.wp_id = e.we_product
    LEFT JOIN dbo.Users u ON u.u_id = e.we_upd_by
    WHERE (ISNULL(@status, '') = '' OR e.we_status = @status)
      AND (@from_date IS NULL OR CAST(e.we_cre_date AS DATE) >= @from_date)
      AND (@to_date   IS NULL OR CAST(e.we_cre_date AS DATE) <= @to_date)
    ORDER BY CASE e.we_status WHEN 'New' THEN 0 ELSE 1 END, e.we_cre_date DESC;
END;
GO

-- Public contact form. Basic limits are also enforced in the API (length, rate limit, honeypot).
CREATE OR ALTER PROCEDURE dbo.createWebEnquiry @json NVARCHAR(MAX), @ip VARCHAR(45)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @name NVARCHAR(100), @phone NVARCHAR(30), @email NVARCHAR(150), @subject NVARCHAR(150), @msg NVARCHAR(2000), @product INT;
    SELECT @name = LTRIM(RTRIM(we_name)), @phone = NULLIF(LTRIM(RTRIM(we_phone)), ''), @email = NULLIF(LTRIM(RTRIM(we_email)), ''),
           @subject = NULLIF(LTRIM(RTRIM(we_subject)), ''), @msg = LTRIM(RTRIM(we_message)), @product = NULLIF(we_product, 0)
    FROM OPENJSON(@json) WITH (we_name NVARCHAR(100), we_phone NVARCHAR(30), we_email NVARCHAR(150),
         we_subject NVARCHAR(150), we_message NVARCHAR(2000), we_product INT);

    IF ISNULL(@name, '') = '' OR ISNULL(@msg, '') = '' BEGIN SELECT 0 AS id, 'Please enter your name and message' AS message; RETURN; END;
    IF @phone IS NULL AND @email IS NULL BEGIN SELECT 0 AS id, 'Please give a phone number or email so we can reply' AS message; RETURN; END;
    IF @product IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.WebProducts WHERE wp_id = @product) SET @product = NULL;

    -- the same IP may send at most 20 enquiries a day
    IF (SELECT COUNT(*) FROM dbo.WebEnquiries WHERE we_ip = @ip AND we_cre_date > DATEADD(DAY, -1, dbo.GetGulfTime())) >= 20
    BEGIN SELECT 0 AS id, 'Too many messages today. Please call or WhatsApp us instead.' AS message; RETURN; END;

    INSERT INTO dbo.WebEnquiries (we_name, we_phone, we_email, we_subject, we_message, we_product, we_ip)
    VALUES (@name, @phone, @email, @subject, @msg, @product, @ip);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Thank you! We will get back to you soon.' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.updateWebEnquiry @id INT, @status VARCHAR(10), @notes NVARCHAR(1000), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @status NOT IN ('New', 'Replied', 'Closed') BEGIN SELECT 0 AS id, 'Invalid status' AS message; RETURN; END;
    UPDATE dbo.WebEnquiries SET we_status = @status, we_notes = NULLIF(LTRIM(RTRIM(@notes)), ''),
           we_upd_by = @user, we_upd_date = dbo.GetGulfTime()
    WHERE we_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteWebEnquiry @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM dbo.WebEnquiries WHERE we_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Menu: Website > … (Admin role 1) ============================== */
DECLARE @webMenuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Website' AND m_parrent = 0 AND m_type = 'Menu');
IF @webMenuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Website', '', 'fa-globe', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @webMenuId = CAST(SCOPE_IDENTITY() AS INT);
END;
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @webMenuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @webMenuId, 1, dbo.GetGulfTime());

DECLARE @items TABLE (n NVARCHAR(50), l VARCHAR(50), s INT);
INSERT INTO @items VALUES ('Website Content', 'website-content', 1), ('Website Products', 'website-products', 2), ('Website Enquiries', 'website-enquiries', 3);

INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
SELECT i.n, i.l, '', @webMenuId, 'MenuItem', 1, dbo.GetGulfTime()
FROM @items i WHERE NOT EXISTS (SELECT 1 FROM dbo.Menus m WHERE m.m_link = i.l)
ORDER BY i.s;

INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m JOIN @items i ON i.l = m.m_link
WHERE NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO
