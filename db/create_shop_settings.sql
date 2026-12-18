-- =====================================================================
-- Shop settings: legal details, address, defaults and legal documents.
--   * Shops gets legal / registration (GST, PAN, trade licence, Shops & Establishment),
--     address and contact, defaults (phone country code, nationality, currency,
--     default bank account) and a bill footer.
--   * ShopDocuments (sd_) — files attached to a shop (licences, certificates,
--     rent agreement …) with number, issue and expiry date.
--   * Option "ShopDocuments" (Menu Allocation > Option, under Masters/HR) — who may see
--     and manage the documents. Admins always may.
--   * Mobile screen "shop_documents" (staff app, view only).
-- Re-runnable. Run after create_cash_management.sql (BankAccounts) and create_mobile_menus.sql.
-- =====================================================================

-- ─── Shops: new columns ────────────────────────────────────────────
IF COL_LENGTH('dbo.Shops', 's_code')            IS NULL ALTER TABLE dbo.Shops ADD s_code            NVARCHAR(20)  NULL;
IF COL_LENGTH('dbo.Shops', 's_legal_name')      IS NULL ALTER TABLE dbo.Shops ADD s_legal_name      NVARCHAR(200) NULL;
IF COL_LENGTH('dbo.Shops', 's_owner_name')      IS NULL ALTER TABLE dbo.Shops ADD s_owner_name      NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.Shops', 's_address')         IS NULL ALTER TABLE dbo.Shops ADD s_address         NVARCHAR(500) NULL;
IF COL_LENGTH('dbo.Shops', 's_city')            IS NULL ALTER TABLE dbo.Shops ADD s_city            NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.Shops', 's_state')           IS NULL ALTER TABLE dbo.Shops ADD s_state           NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.Shops', 's_pincode')         IS NULL ALTER TABLE dbo.Shops ADD s_pincode         NVARCHAR(20)  NULL;
IF COL_LENGTH('dbo.Shops', 's_country')         IS NULL ALTER TABLE dbo.Shops ADD s_country         NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.Shops', 's_phone')           IS NULL ALTER TABLE dbo.Shops ADD s_phone           NVARCHAR(30)  NULL;
IF COL_LENGTH('dbo.Shops', 's_email')           IS NULL ALTER TABLE dbo.Shops ADD s_email           NVARCHAR(150) NULL;
IF COL_LENGTH('dbo.Shops', 's_gst_no')          IS NULL ALTER TABLE dbo.Shops ADD s_gst_no          NVARCHAR(20)  NULL;
IF COL_LENGTH('dbo.Shops', 's_pan_no')          IS NULL ALTER TABLE dbo.Shops ADD s_pan_no          NVARCHAR(20)  NULL;
IF COL_LENGTH('dbo.Shops', 's_licence_no')      IS NULL ALTER TABLE dbo.Shops ADD s_licence_no      NVARCHAR(50)  NULL;
IF COL_LENGTH('dbo.Shops', 's_licence_expiry')  IS NULL ALTER TABLE dbo.Shops ADD s_licence_expiry  DATE          NULL;
IF COL_LENGTH('dbo.Shops', 's_shop_est_no')     IS NULL ALTER TABLE dbo.Shops ADD s_shop_est_no     NVARCHAR(50)  NULL;
IF COL_LENGTH('dbo.Shops', 's_shop_est_expiry') IS NULL ALTER TABLE dbo.Shops ADD s_shop_est_expiry DATE          NULL;
IF COL_LENGTH('dbo.Shops', 's_country_code')    IS NULL ALTER TABLE dbo.Shops ADD s_country_code    NVARCHAR(10)  NULL;
IF COL_LENGTH('dbo.Shops', 's_nationality')     IS NULL ALTER TABLE dbo.Shops ADD s_nationality     NVARCHAR(100) NULL;
IF COL_LENGTH('dbo.Shops', 's_currency')        IS NULL ALTER TABLE dbo.Shops ADD s_currency        VARCHAR(3)    NULL;
IF COL_LENGTH('dbo.Shops', 's_bank_account')    IS NULL ALTER TABLE dbo.Shops ADD s_bank_account    INT           NULL;
IF COL_LENGTH('dbo.Shops', 's_bill_footer')     IS NULL ALTER TABLE dbo.Shops ADD s_bill_footer     NVARCHAR(500) NULL;
IF COL_LENGTH('dbo.Shops', 's_upd_by')          IS NULL ALTER TABLE dbo.Shops ADD s_upd_by          INT           NULL;
IF COL_LENGTH('dbo.Shops', 's_upd_date')        IS NULL ALTER TABLE dbo.Shops ADD s_upd_date        DATETIME      NULL;
GO
IF OBJECT_ID('dbo.FK_Shops_BankAccount', 'F') IS NULL
    ALTER TABLE dbo.Shops ADD CONSTRAINT FK_Shops_BankAccount FOREIGN KEY (s_bank_account) REFERENCES dbo.BankAccounts(ba_id);
GO
-- The shops are in India: fill the defaults once where nothing is set yet.
UPDATE dbo.Shops SET s_country_code = '+91'   WHERE s_country_code IS NULL;
UPDATE dbo.Shops SET s_nationality  = 'Indian' WHERE s_nationality  IS NULL;
UPDATE dbo.Shops SET s_currency     = 'INR'   WHERE s_currency     IS NULL;
UPDATE dbo.Shops SET s_country      = 'India' WHERE s_country      IS NULL;
GO

-- ─── Legal documents attached to a shop ────────────────────────────
IF OBJECT_ID('dbo.ShopDocuments', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.ShopDocuments (
        sd_id          INT IDENTITY(1,1) PRIMARY KEY,
        sd_shop        INT NOT NULL CONSTRAINT FK_ShopDocuments_Shop REFERENCES dbo.Shops(s_id) ON DELETE CASCADE,
        sd_type        NVARCHAR(50)  NOT NULL,          -- Trade Licence, GST Certificate, PAN Card, …
        sd_number      NVARCHAR(100) NULL,
        sd_issue_date  DATE          NULL,
        sd_expiry_date DATE          NULL,
        sd_file_path   NVARCHAR(200) NULL,              -- stored file name in <FileLocation>/shop-documents
        sd_file_name   NVARCHAR(260) NULL,              -- original file name
        sd_remarks     NVARCHAR(500) NULL,
        sd_cre_by      INT NOT NULL,
        sd_cre_date    DATETIME NOT NULL CONSTRAINT DF_ShopDocuments_CreDate DEFAULT (dbo.GetGulfTime()),
        sd_upd_by      INT NULL,
        sd_upd_date    DATETIME NULL
    );
    CREATE INDEX IX_ShopDocuments_Shop ON dbo.ShopDocuments (sd_shop);
END
GO

-- ─── Permission: Option "ShopDocuments" ────────────────────────────
DECLARE @parent INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Masters' AND m_parrent = 0 AND m_type = 'Menu');
IF @parent IS NULL SET @parent = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');
IF @parent IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_type = 'Option' AND m_link = 'ShopDocuments')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Shop Documents', 'ShopDocuments', 'fa-folder-open', @parent, 'Option', 1, dbo.GetGulfTime());
DECLARE @opt INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_type = 'Option' AND m_link = 'ShopDocuments');
IF @opt IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @opt)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @opt, 1, dbo.GetGulfTime());
GO

-- 'Y' when @username is an active admin or has the ShopDocuments option.
CREATE OR ALTER FUNCTION dbo.fn_canSeeShopDocuments (@username NVARCHAR(100))
RETURNS CHAR(1)
AS
BEGIN
    DECLARE @id INT, @admin CHAR(1);
    SELECT @id = u_id, @admin = ISNULL(u_is_admin, 'N') FROM dbo.Users
    WHERE u_username = @username AND ISNULL(u_active_yn, 'Y') = 'Y';
    IF @id IS NULL RETURN 'N';
    IF @admin = 'Y' RETURN 'Y';
    RETURN dbo.fn_hasOption(@id, 'ShopDocuments');
END
GO

-- ─── Mobile screen (view only), given to the admin role once ───────
IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'shop_documents')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('shop_documents', 'Shop Details & Documents', 'GST, licences, bank and legal documents of each shop', 'fa-folder-open', 120);
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu WHERE m.mm_key = 'shop_documents')
        INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
        SELECT 1, m.mm_id, m.mm_sort, 'N' FROM dbo.MobileMenus m WHERE m.mm_key = 'shop_documents';
END
GO

-- ─── Shops list / one shop ─────────────────────────────────────────
-- s_doc_count = documents attached; s_doc_alerts = documents or registrations expired or expiring within 30 days.
CREATE OR ALTER PROCEDURE dbo.getShops
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @today DATE = CAST(dbo.GetGulfTime() AS DATE);
    SELECT s.*, CONCAT(u.u_username, ' ', u.u_name) AS s_cre_by_name,
           ba.ba_name AS s_bank_account_name,
           ISNULL(d.cnt, 0) AS s_doc_count,
           ISNULL(d.alerts, 0)
             + CASE WHEN s.s_licence_expiry  IS NOT NULL AND s.s_licence_expiry  <= DATEADD(DAY, 30, @today) THEN 1 ELSE 0 END
             + CASE WHEN s.s_shop_est_expiry IS NOT NULL AND s.s_shop_est_expiry <= DATEADD(DAY, 30, @today) THEN 1 ELSE 0 END AS s_doc_alerts
    FROM dbo.Shops s
    LEFT JOIN dbo.Users u ON u.u_id = s.s_cre_by
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = s.s_bank_account
    OUTER APPLY (SELECT COUNT(*) AS cnt,
                        SUM(CASE WHEN sd.sd_expiry_date <= DATEADD(DAY, 30, @today) THEN 1 ELSE 0 END) AS alerts
                 FROM dbo.ShopDocuments sd WHERE sd.sd_shop = s.s_id) d
    ORDER BY s.s_id DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.getShop
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @today DATE = CAST(dbo.GetGulfTime() AS DATE);
    SELECT s.*, CONCAT(u.u_username, ' ', u.u_name) AS s_cre_by_name,
           ba.ba_name AS s_bank_account_name,
           ISNULL(d.cnt, 0) AS s_doc_count,
           ISNULL(d.alerts, 0)
             + CASE WHEN s.s_licence_expiry  IS NOT NULL AND s.s_licence_expiry  <= DATEADD(DAY, 30, @today) THEN 1 ELSE 0 END
             + CASE WHEN s.s_shop_est_expiry IS NOT NULL AND s.s_shop_est_expiry <= DATEADD(DAY, 30, @today) THEN 1 ELSE 0 END AS s_doc_alerts
    FROM dbo.Shops s
    LEFT JOIN dbo.Users u ON u.u_id = s.s_cre_by
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = s.s_bank_account
    OUTER APPLY (SELECT COUNT(*) AS cnt,
                        SUM(CASE WHEN sd.sd_expiry_date <= DATEADD(DAY, 30, @today) THEN 1 ELSE 0 END) AS alerts
                 FROM dbo.ShopDocuments sd WHERE sd.sd_shop = s.s_id) d
    WHERE s.s_id = @id;
END
GO

-- ─── Save a shop (all settings). Older callers pass only the first four parameters. ───
CREATE OR ALTER PROCEDURE dbo.createOrUpdateShop
    @s_id              INT,
    @s_name            NVARCHAR(100),
    @s_active_yn       CHAR(1),
    @s_cre_by          INT,
    @s_code            NVARCHAR(20)  = NULL,
    @s_legal_name      NVARCHAR(200) = NULL,
    @s_owner_name      NVARCHAR(100) = NULL,
    @s_address         NVARCHAR(500) = NULL,
    @s_city            NVARCHAR(100) = NULL,
    @s_state           NVARCHAR(100) = NULL,
    @s_pincode         NVARCHAR(20)  = NULL,
    @s_country         NVARCHAR(100) = NULL,
    @s_phone           NVARCHAR(30)  = NULL,
    @s_email           NVARCHAR(150) = NULL,
    @s_gst_no          NVARCHAR(20)  = NULL,
    @s_pan_no          NVARCHAR(20)  = NULL,
    @s_licence_no      NVARCHAR(50)  = NULL,
    @s_licence_expiry  DATE          = NULL,
    @s_shop_est_no     NVARCHAR(50)  = NULL,
    @s_shop_est_expiry DATE          = NULL,
    @s_country_code    NVARCHAR(10)  = NULL,
    @s_nationality     NVARCHAR(100) = NULL,
    @s_currency        VARCHAR(3)    = NULL,
    @s_bank_account    INT           = NULL,
    @s_bill_footer     NVARCHAR(500) = NULL,
    @all               CHAR(1)       = 'N'     -- 'Y' = the settings parameters are sent (new screen)
AS
BEGIN
    SET NOCOUNT ON;
    SET @s_name   = LTRIM(RTRIM(ISNULL(@s_name, '')));
    SET @s_gst_no = NULLIF(UPPER(REPLACE(LTRIM(RTRIM(ISNULL(@s_gst_no, ''))), ' ', '')), '');
    SET @s_pan_no = NULLIF(UPPER(REPLACE(LTRIM(RTRIM(ISNULL(@s_pan_no, ''))), ' ', '')), '');
    SET @s_code   = NULLIF(UPPER(LTRIM(RTRIM(ISNULL(@s_code, '')))), '');
    SET @s_currency = NULLIF(UPPER(LTRIM(RTRIM(ISNULL(@s_currency, '')))), '');
    IF @s_bank_account = 0 SET @s_bank_account = NULL;

    IF @s_name = ''
    BEGIN SELECT 0 AS id, 'Shop name is required' AS message; RETURN; END
    IF EXISTS (SELECT 1 FROM dbo.Shops WHERE s_name = @s_name AND s_id <> @s_id)
    BEGIN SELECT 0 AS id, 'Another shop already has this name' AS message; RETURN; END
    IF @s_code IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Shops WHERE s_code = @s_code AND s_id <> @s_id)
    BEGIN SELECT 0 AS id, 'Another shop already uses code ' + @s_code AS message; RETURN; END
    -- GSTIN: 2-digit state code, 10-character PAN, entity number, Z, check character
    IF @s_gst_no IS NOT NULL AND (LEN(@s_gst_no) <> 15 OR @s_gst_no NOT LIKE '[0-9][0-9][A-Z][A-Z][A-Z][A-Z][A-Z][0-9][0-9][0-9][0-9][A-Z][0-9A-Z]Z[0-9A-Z]')
    BEGIN SELECT 0 AS id, 'GST number should be 15 characters, like 32ABCDE1234F1Z5' AS message; RETURN; END
    IF @s_pan_no IS NOT NULL AND (LEN(@s_pan_no) <> 10 OR @s_pan_no NOT LIKE '[A-Z][A-Z][A-Z][A-Z][A-Z][0-9][0-9][0-9][0-9][A-Z]')
    BEGIN SELECT 0 AS id, 'PAN should be 10 characters, like ABCDE1234F' AS message; RETURN; END
    IF @s_gst_no IS NOT NULL AND @s_pan_no IS NOT NULL AND SUBSTRING(@s_gst_no, 3, 10) <> @s_pan_no
    BEGIN SELECT 0 AS id, 'The PAN inside the GST number (' + SUBSTRING(@s_gst_no, 3, 10) + ') does not match the PAN' AS message; RETURN; END
    IF @s_currency IS NOT NULL AND (LEN(@s_currency) <> 3 OR @s_currency LIKE '%[^A-Z]%')
    BEGIN SELECT 0 AS id, 'Currency should be a 3-letter code such as INR' AS message; RETURN; END
    IF @s_bank_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @s_bank_account)
    BEGIN SELECT 0 AS id, 'Bank account not found' AS message; RETURN; END

    IF @s_id = 0
    BEGIN
        INSERT INTO dbo.Shops (s_name, s_active_yn, s_cre_by, s_cre_date, s_code, s_legal_name, s_owner_name, s_address, s_city, s_state,
                               s_pincode, s_country, s_phone, s_email, s_gst_no, s_pan_no, s_licence_no, s_licence_expiry, s_shop_est_no,
                               s_shop_est_expiry, s_country_code, s_nationality, s_currency, s_bank_account, s_bill_footer)
        VALUES (@s_name, ISNULL(@s_active_yn, 'Y'), @s_cre_by, dbo.GetGulfTime(), @s_code, @s_legal_name, @s_owner_name, @s_address, @s_city, @s_state,
                @s_pincode, ISNULL(@s_country, 'India'), @s_phone, @s_email, @s_gst_no, @s_pan_no, @s_licence_no, @s_licence_expiry, @s_shop_est_no,
                @s_shop_est_expiry, ISNULL(NULLIF(@s_country_code, ''), '+91'), ISNULL(NULLIF(@s_nationality, ''), 'Indian'), ISNULL(@s_currency, 'INR'),
                @s_bank_account, @s_bill_footer);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
        RETURN;
    END

    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @s_id)
    BEGIN SELECT 0 AS id, 'Shop not found' AS message; RETURN; END

    IF @all = 'Y'
        UPDATE dbo.Shops SET
            s_name = @s_name, s_active_yn = @s_active_yn, s_code = @s_code, s_legal_name = @s_legal_name, s_owner_name = @s_owner_name,
            s_address = @s_address, s_city = @s_city, s_state = @s_state, s_pincode = @s_pincode, s_country = @s_country,
            s_phone = @s_phone, s_email = @s_email, s_gst_no = @s_gst_no, s_pan_no = @s_pan_no,
            s_licence_no = @s_licence_no, s_licence_expiry = @s_licence_expiry, s_shop_est_no = @s_shop_est_no, s_shop_est_expiry = @s_shop_est_expiry,
            s_country_code = @s_country_code, s_nationality = @s_nationality, s_currency = @s_currency,
            s_bank_account = @s_bank_account, s_bill_footer = @s_bill_footer,
            s_upd_by = @s_cre_by, s_upd_date = dbo.GetGulfTime()
        WHERE s_id = @s_id;
    ELSE
        UPDATE dbo.Shops SET s_name = @s_name, s_active_yn = @s_active_yn, s_upd_by = @s_cre_by, s_upd_date = dbo.GetGulfTime()
        WHERE s_id = @s_id;
    SELECT @s_id AS id, 'Success' AS message;
END
GO

-- A shop that is used anywhere (any table column named *_shop) cannot be deleted — make it inactive instead.
CREATE OR ALTER PROCEDURE dbo.deleteShop
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @id)
    BEGIN SELECT 0 AS id, 'Data Not Found' AS message; RETURN; END

    DECLARE @tbl SYSNAME, @col SYSNAME, @sql NVARCHAR(500), @used INT, @where NVARCHAR(400) = '';
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT col.TABLE_NAME, col.COLUMN_NAME
        FROM INFORMATION_SCHEMA.COLUMNS col
        JOIN INFORMATION_SCHEMA.TABLES tb ON tb.TABLE_NAME = col.TABLE_NAME AND tb.TABLE_SCHEMA = col.TABLE_SCHEMA AND tb.TABLE_TYPE = 'BASE TABLE'
        WHERE col.TABLE_SCHEMA = 'dbo' AND col.COLUMN_NAME LIKE '%[_]shop' AND col.TABLE_NAME <> 'Shops'
          AND col.DATA_TYPE IN ('int', 'smallint', 'bigint');
    OPEN c;
    FETCH NEXT FROM c INTO @tbl, @col;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @used = 0;
        SET @sql = N'SELECT @u = CASE WHEN EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' WHERE ' + QUOTENAME(@col) + N' = @id) THEN 1 ELSE 0 END';
        EXEC sp_executesql @sql, N'@id INT, @u INT OUTPUT', @id = @id, @u = @used OUTPUT;
        IF @used = 1 SET @where = @where + CASE WHEN @where = '' THEN '' ELSE ', ' END + @tbl;
        FETCH NEXT FROM c INTO @tbl, @col;
    END
    CLOSE c; DEALLOCATE c;

    IF @where <> ''
    BEGIN SELECT 0 AS id, 'This shop is used in ' + @where + ' — make it inactive instead of deleting it' AS message; RETURN; END
    BEGIN TRY
        DELETE FROM dbo.Shops WHERE s_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END TRY
    BEGIN CATCH
        SELECT 0 AS id, 'This shop is used by other records — make it inactive instead' AS message;
    END CATCH
END
GO

-- ─── Shop documents ────────────────────────────────────────────────
-- @shop = 0 → all shops. sd_status: Expired / Expiring (≤ 30 days) / Valid / No expiry.
CREATE OR ALTER PROCEDURE dbo.getShopDocuments
    @shop     INT = 0,
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    IF dbo.fn_canSeeShopDocuments(@username) <> 'Y' RETURN;
    DECLARE @today DATE = CAST(dbo.GetGulfTime() AS DATE);
    SELECT sd.sd_id, sd.sd_shop, s.s_name AS sd_shop_name, sd.sd_type, sd.sd_number, sd.sd_issue_date, sd.sd_expiry_date,
           sd.sd_file_path, sd.sd_file_name, sd.sd_remarks,
           CASE WHEN sd.sd_expiry_date IS NULL THEN NULL ELSE DATEDIFF(DAY, @today, sd.sd_expiry_date) END AS sd_days_left,
           CASE WHEN sd.sd_expiry_date IS NULL THEN 'No expiry'
                WHEN sd.sd_expiry_date < @today THEN 'Expired'
                WHEN sd.sd_expiry_date <= DATEADD(DAY, 30, @today) THEN 'Expiring'
                ELSE 'Valid' END AS sd_status,
           sd.sd_cre_by, CONCAT(u.u_username, ' ', u.u_name) AS sd_cre_by_name, sd.sd_cre_date,
           CONCAT(uu.u_username, ' ', uu.u_name) AS sd_upd_by_name, sd.sd_upd_date
    FROM dbo.ShopDocuments sd
    JOIN dbo.Shops s ON s.s_id = sd.sd_shop
    LEFT JOIN dbo.Users u  ON u.u_id  = sd.sd_cre_by
    LEFT JOIN dbo.Users uu ON uu.u_id = sd.sd_upd_by
    WHERE @shop = 0 OR sd.sd_shop = @shop
    ORDER BY s.s_name, CASE WHEN sd.sd_expiry_date IS NULL THEN 1 ELSE 0 END, sd.sd_expiry_date, sd.sd_type;
END
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateShopDocument
    @sd_id          INT,
    @sd_shop        INT,
    @sd_type        NVARCHAR(50),
    @sd_number      NVARCHAR(100),
    @sd_issue_date  DATE,
    @sd_expiry_date DATE,
    @sd_file_path   NVARCHAR(200),
    @sd_file_name   NVARCHAR(260),
    @sd_remarks     NVARCHAR(500),
    @username       NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @user INT = (SELECT u_id FROM dbo.Users WHERE u_username = @username);
    IF dbo.fn_canSeeShopDocuments(@username) <> 'Y'
    BEGIN SELECT 0 AS id, 'You do not have the Shop Documents permission' AS message; RETURN; END
    SET @sd_type = LTRIM(RTRIM(ISNULL(@sd_type, '')));
    IF @sd_type = ''
    BEGIN SELECT 0 AS id, 'Choose the document type' AS message; RETURN; END
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @sd_shop)
    BEGIN SELECT 0 AS id, 'Shop not found' AS message; RETURN; END
    IF @sd_issue_date IS NOT NULL AND @sd_expiry_date IS NOT NULL AND @sd_expiry_date < @sd_issue_date
    BEGIN SELECT 0 AS id, 'Expiry date is before the issue date' AS message; RETURN; END
    IF @sd_id = 0 AND NULLIF(@sd_file_path, '') IS NULL
    BEGIN SELECT 0 AS id, 'Attach the document file' AS message; RETURN; END

    IF @sd_id = 0
    BEGIN
        INSERT INTO dbo.ShopDocuments (sd_shop, sd_type, sd_number, sd_issue_date, sd_expiry_date, sd_file_path, sd_file_name, sd_remarks, sd_cre_by)
        VALUES (@sd_shop, @sd_type, NULLIF(@sd_number, ''), @sd_issue_date, @sd_expiry_date, @sd_file_path, @sd_file_name, NULLIF(@sd_remarks, ''), ISNULL(@user, 0));
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Document saved' AS message;
        RETURN;
    END
    IF NOT EXISTS (SELECT 1 FROM dbo.ShopDocuments WHERE sd_id = @sd_id)
    BEGIN SELECT 0 AS id, 'Document not found' AS message; RETURN; END
    UPDATE dbo.ShopDocuments SET
        sd_shop = @sd_shop, sd_type = @sd_type, sd_number = NULLIF(@sd_number, ''),
        sd_issue_date = @sd_issue_date, sd_expiry_date = @sd_expiry_date,
        sd_file_path = ISNULL(NULLIF(@sd_file_path, ''), sd_file_path),          -- keep the file unless a new one is attached
        sd_file_name = CASE WHEN NULLIF(@sd_file_path, '') IS NULL THEN sd_file_name ELSE @sd_file_name END,
        sd_remarks = NULLIF(@sd_remarks, ''), sd_upd_by = @user, sd_upd_date = dbo.GetGulfTime()
    WHERE sd_id = @sd_id;
    SELECT @sd_id AS id, 'Document updated' AS message;
END
GO

-- The file stays on disk (can be recovered); only the record is removed.
CREATE OR ALTER PROCEDURE dbo.deleteShopDocument
    @id       INT,
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    IF dbo.fn_canSeeShopDocuments(@username) <> 'Y'
    BEGIN SELECT 0 AS id, 'You do not have the Shop Documents permission' AS message; RETURN; END
    IF NOT EXISTS (SELECT 1 FROM dbo.ShopDocuments WHERE sd_id = @id)
    BEGIN SELECT 0 AS id, 'Document not found' AS message; RETURN; END
    DELETE FROM dbo.ShopDocuments WHERE sd_id = @id;
    SELECT @id AS id, 'Document deleted' AS message;
END
GO

-- Stored file name of a document the user may open (NULL = not allowed / not found).
CREATE OR ALTER PROCEDURE dbo.getShopDocumentFile
    @id       INT,
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT sd_file_path, sd_file_name FROM dbo.ShopDocuments
    WHERE sd_id = @id AND dbo.fn_canSeeShopDocuments(@username) = 'Y';
END
GO
