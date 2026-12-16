/*
    Online shop customers (shop.mizarafancy.com): accounts + delivery addresses.
    Sign-in: username or email + password (PBKDF2 hash made in C#), or Google (sc_google_sub).
    Separate from the ERP's Customers table (walk-in / trade customers).
    API    : StoreAccountController (/api/Store/account/, anonymous + customer cookie) -> IStoreAccount -> StoreAccountRepository
             CatalogController-style ERP page "Shop Customers" -> getShopCustomers / setShopCustomerActive
    Config : Constants SHOP_GOOGLE_CLIENT_ID (Google OAuth web client ID; empty = Google button hidden)
    Safe to re-run. Run as UTF-8 (sqlcmd -I -f 65001).
*/
SET NOCOUNT ON;
GO

IF OBJECT_ID('dbo.ShopCustomers', 'U') IS NULL
CREATE TABLE dbo.ShopCustomers
(
    sc_id                INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ShopCustomers PRIMARY KEY,
    sc_name              NVARCHAR(100)  NOT NULL,
    sc_username          VARCHAR(30)    NULL,      -- lower-case a-z 0-9 . _
    sc_email             VARCHAR(150)   NULL,      -- lower-case
    sc_email_verified_yn CHAR(1)        NOT NULL CONSTRAINT DF_ShopCustomers_EmailVer DEFAULT ('N'),
    sc_phone             VARCHAR(20)    NULL,
    sc_password_hash     VARCHAR(200)   NULL,      -- NULL = Google-only account
    sc_google_sub        VARCHAR(100)   NULL,      -- Google account id
    sc_picture           VARCHAR(400)   NULL,      -- Google profile photo URL
    sc_token_version     INT            NOT NULL CONSTRAINT DF_ShopCustomers_TokenVer DEFAULT (1),   -- bump = sign out everywhere
    sc_failed_logins     INT            NOT NULL CONSTRAINT DF_ShopCustomers_Failed DEFAULT (0),
    sc_locked_until      DATETIME       NULL,
    sc_last_login        DATETIME       NULL,
    sc_active_yn         CHAR(1)        NOT NULL CONSTRAINT DF_ShopCustomers_Active DEFAULT ('Y'),
    sc_cre_date          DATETIME       NOT NULL CONSTRAINT DF_ShopCustomers_CreDate DEFAULT (dbo.GetGulfTime()),
    sc_upd_date          DATETIME       NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_ShopCustomers_Username')
    CREATE UNIQUE INDEX UX_ShopCustomers_Username ON dbo.ShopCustomers (sc_username) WHERE sc_username IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_ShopCustomers_Email')
    CREATE UNIQUE INDEX UX_ShopCustomers_Email ON dbo.ShopCustomers (sc_email) WHERE sc_email IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_ShopCustomers_Google')
    CREATE UNIQUE INDEX UX_ShopCustomers_Google ON dbo.ShopCustomers (sc_google_sub) WHERE sc_google_sub IS NOT NULL;
GO

IF OBJECT_ID('dbo.ShopCustomerAddresses', 'U') IS NULL
CREATE TABLE dbo.ShopCustomerAddresses
(
    sca_id         INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ShopCustomerAddresses PRIMARY KEY,
    sca_customer   INT            NOT NULL CONSTRAINT FK_ShopCustomerAddresses_Customer REFERENCES dbo.ShopCustomers (sc_id),
    sca_name       NVARCHAR(100)  NOT NULL,     -- receiver
    sca_phone      VARCHAR(20)    NOT NULL,
    sca_line1      NVARCHAR(200)  NOT NULL,     -- house / flat, building
    sca_line2      NVARCHAR(200)  NULL,         -- street, area
    sca_landmark   NVARCHAR(150)  NULL,
    sca_city       NVARCHAR(100)  NOT NULL,
    sca_district   NVARCHAR(100)  NULL,
    sca_state      NVARCHAR(60)   NOT NULL,
    sca_pincode    VARCHAR(6)     NOT NULL,
    sca_country    NVARCHAR(60)   NOT NULL CONSTRAINT DF_ShopCustomerAddresses_Country DEFAULT (N'India'),
    sca_type       VARCHAR(10)    NOT NULL CONSTRAINT DF_ShopCustomerAddresses_Type DEFAULT ('Home'),   -- Home / Work / Other
    sca_default_yn CHAR(1)        NOT NULL CONSTRAINT DF_ShopCustomerAddresses_Default DEFAULT ('N'),
    sca_active_yn  CHAR(1)        NOT NULL CONSTRAINT DF_ShopCustomerAddresses_Active DEFAULT ('Y'),  -- 'N' = deleted by customer (kept for past orders)
    sca_cre_date   DATETIME       NOT NULL CONSTRAINT DF_ShopCustomerAddresses_CreDate DEFAULT (dbo.GetGulfTime()),
    sca_upd_date   DATETIME       NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ShopCustomerAddresses_Customer')
    CREATE INDEX IX_ShopCustomerAddresses_Customer ON dbo.ShopCustomerAddresses (sca_customer, sca_active_yn);
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = 'SHOP_GOOGLE_CLIENT_ID')
    INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
    VALUES ('SHOP_GOOGLE_CLIENT_ID', 'Online shop: Google sign-in client ID', 'Text', '',
            'Google Cloud > APIs & Services > Credentials > OAuth client ID (Web application), authorised JavaScript origin https://shop.mizarafancy.com. Empty = no Google button.', 1, dbo.GetGulfTime());
GO

/* ============================== Accounts ============================== */
-- Profile fields only (never the password hash)
CREATE OR ALTER PROCEDURE dbo.shopGetCustomer @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT sc_id, sc_name, sc_username, sc_email, sc_email_verified_yn, sc_phone, sc_picture, sc_token_version, sc_active_yn,
           CASE WHEN sc_password_hash IS NULL THEN 'N' ELSE 'Y' END AS sc_has_password,
           CASE WHEN sc_google_sub IS NULL THEN 'N' ELSE 'Y' END AS sc_google_linked
    FROM dbo.ShopCustomers WHERE sc_id = @id;
END;
GO

-- For password sign-in: @login = username or email (lower-case)
CREATE OR ALTER PROCEDURE dbo.shopGetCustomerForLogin @login VARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP 1 sc_id, sc_password_hash, sc_active_yn, sc_locked_until, sc_failed_logins, sc_token_version,
           CASE WHEN sc_locked_until > dbo.GetGulfTime() THEN 'Y' ELSE 'N' END AS sc_locked_yn
    FROM dbo.ShopCustomers
    WHERE sc_username = @login OR sc_email = @login;
END;
GO

-- @ok = 'Y': reset failures, stamp last login. 'N': count a failure; 5 in a row lock the account for 15 minutes.
CREATE OR ALTER PROCEDURE dbo.shopRecordLogin @id INT, @ok CHAR(1)
AS
BEGIN
    SET NOCOUNT ON;
    IF @ok = 'Y'
        UPDATE dbo.ShopCustomers SET sc_failed_logins = 0, sc_locked_until = NULL, sc_last_login = dbo.GetGulfTime() WHERE sc_id = @id;
    ELSE
        UPDATE dbo.ShopCustomers
        SET sc_failed_logins = sc_failed_logins + 1,
            sc_locked_until = CASE WHEN sc_failed_logins + 1 >= 5 THEN DATEADD(MINUTE, 15, dbo.GetGulfTime()) ELSE sc_locked_until END
        WHERE sc_id = @id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.shopRegisterCustomer
    @name NVARCHAR(100), @username VARCHAR(30), @email VARCHAR(150), @phone VARCHAR(20), @hash VARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET @username = NULLIF(LOWER(LTRIM(RTRIM(@username))), '');
    SET @email = NULLIF(LOWER(LTRIM(RTRIM(@email))), '');
    IF ISNULL(LTRIM(RTRIM(@name)), '') = '' BEGIN SELECT 0 AS id, 'Please enter your name' AS message; RETURN; END;
    IF @username IS NULL AND @email IS NULL BEGIN SELECT 0 AS id, 'Enter a username or an email' AS message; RETURN; END;
    IF @username IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_username = @username OR sc_email = @username)
    BEGIN SELECT 0 AS id, 'This username is taken. Try another one.' AS message; RETURN; END;
    IF @email IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_email = @email OR sc_username = @email)
    BEGIN SELECT 0 AS id, 'An account with this email already exists. Please sign in.' AS message; RETURN; END;

    INSERT INTO dbo.ShopCustomers (sc_name, sc_username, sc_email, sc_phone, sc_password_hash, sc_last_login)
    VALUES (LTRIM(RTRIM(@name)), @username, @email, NULLIF(LTRIM(RTRIM(@phone)), ''), @hash, dbo.GetGulfTime());
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
END;
GO

-- Google sign-in: by Google id; else link to an account with the same (verified) email; else create one.
CREATE OR ALTER PROCEDURE dbo.shopGoogleLogin
    @sub VARCHAR(100), @email VARCHAR(150), @email_verified CHAR(1), @name NVARCHAR(100), @picture VARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @email = NULLIF(LOWER(LTRIM(RTRIM(@email))), '');
    DECLARE @id INT = (SELECT sc_id FROM dbo.ShopCustomers WHERE sc_google_sub = @sub);
    BEGIN TRAN;
    IF @id IS NULL AND @email IS NOT NULL AND @email_verified = 'Y'
    BEGIN
        SELECT @id = sc_id FROM dbo.ShopCustomers WITH (UPDLOCK, HOLDLOCK) WHERE sc_email = @email;
        IF @id IS NOT NULL
            UPDATE dbo.ShopCustomers SET sc_google_sub = @sub, sc_email_verified_yn = 'Y', sc_picture = ISNULL(@picture, sc_picture), sc_upd_date = dbo.GetGulfTime()
            WHERE sc_id = @id;
    END;
    IF @id IS NULL
    BEGIN
        INSERT INTO dbo.ShopCustomers (sc_name, sc_email, sc_email_verified_yn, sc_google_sub, sc_picture)
        VALUES (ISNULL(NULLIF(LTRIM(RTRIM(@name)), ''), N'Customer'),
                CASE WHEN @email_verified = 'Y' AND NOT EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_email = @email OR sc_username = @email) THEN @email END,
                CASE WHEN @email_verified = 'Y' THEN 'Y' ELSE 'N' END, @sub, @picture);
        SET @id = CAST(SCOPE_IDENTITY() AS INT);
    END
    ELSE
        UPDATE dbo.ShopCustomers SET sc_picture = ISNULL(@picture, sc_picture) WHERE sc_id = @id;
    COMMIT;

    IF EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_id = @id AND sc_active_yn = 'N')
    BEGIN SELECT 0 AS id, 'This account is blocked. Please contact the shop.' AS message; RETURN; END;
    EXEC dbo.shopRecordLogin @id, 'Y';
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- @json = { sc_name, sc_username, sc_email, sc_phone }  (email of a Google-verified account cannot be changed here)
CREATE OR ALTER PROCEDURE dbo.shopUpdateCustomer @id INT, @json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @name NVARCHAR(100), @username VARCHAR(30), @email VARCHAR(150), @phone VARCHAR(20);
    SELECT @name = LTRIM(RTRIM(sc_name)), @username = NULLIF(LOWER(LTRIM(RTRIM(sc_username))), ''),
           @email = NULLIF(LOWER(LTRIM(RTRIM(sc_email))), ''), @phone = NULLIF(LTRIM(RTRIM(sc_phone)), '')
    FROM OPENJSON(@json) WITH (sc_name NVARCHAR(100), sc_username VARCHAR(30), sc_email VARCHAR(150), sc_phone VARCHAR(20));

    IF ISNULL(@name, '') = '' BEGIN SELECT 0 AS id, 'Please enter your name' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_id = @id AND sc_google_sub IS NOT NULL AND sc_email_verified_yn = 'Y' AND ISNULL(sc_email, '') <> ISNULL(@email, ''))
    BEGIN SELECT 0 AS id, 'Your email comes from your Google account and cannot be changed here' AS message; RETURN; END;
    IF @username IS NULL AND @email IS NULL AND NOT EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_id = @id AND sc_google_sub IS NOT NULL)
    BEGIN SELECT 0 AS id, 'Keep a username or an email to sign in with' AS message; RETURN; END;
    IF @username IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE (sc_username = @username OR sc_email = @username) AND sc_id <> @id)
    BEGIN SELECT 0 AS id, 'This username is taken. Try another one.' AS message; RETURN; END;
    IF @email IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE (sc_email = @email OR sc_username = @email) AND sc_id <> @id)
    BEGIN SELECT 0 AS id, 'Another account already uses this email' AS message; RETURN; END;

    UPDATE dbo.ShopCustomers
    SET sc_name = @name, sc_username = @username, sc_phone = @phone,
        sc_email_verified_yn = CASE WHEN ISNULL(sc_email, '') = ISNULL(@email, '') THEN sc_email_verified_yn ELSE 'N' END,
        sc_email = @email, sc_upd_date = dbo.GetGulfTime()
    WHERE sc_id = @id;
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- New password hash; signs the customer out on other devices (token version + 1)
CREATE OR ALTER PROCEDURE dbo.shopSetPassword @id INT, @hash VARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.ShopCustomers SET sc_password_hash = @hash, sc_token_version = sc_token_version + 1, sc_failed_logins = 0,
           sc_locked_until = NULL, sc_upd_date = dbo.GetGulfTime()
    WHERE sc_id = @id;
    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.shopGetPasswordHash @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT sc_password_hash FROM dbo.ShopCustomers WHERE sc_id = @id;
END;
GO

/* ============================== Addresses ============================== */
CREATE OR ALTER PROCEDURE dbo.shopGetAddresses @customer INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT sca_id, sca_name, sca_phone, sca_line1, sca_line2, sca_landmark, sca_city, sca_district, sca_state, sca_pincode,
           sca_country, sca_type, sca_default_yn
    FROM dbo.ShopCustomerAddresses
    WHERE sca_customer = @customer AND sca_active_yn = 'Y'
    ORDER BY CASE WHEN sca_default_yn = 'Y' THEN 0 ELSE 1 END, sca_id DESC;
END;
GO

-- @json = { sca_id, sca_name, sca_phone, sca_line1, sca_line2, sca_landmark, sca_city, sca_district, sca_state, sca_pincode, sca_type, sca_default_yn }
CREATE OR ALTER PROCEDURE dbo.shopSaveAddress @customer INT, @json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @a TABLE (sca_id INT, sca_name NVARCHAR(100), sca_phone VARCHAR(20), sca_line1 NVARCHAR(200), sca_line2 NVARCHAR(200),
                      sca_landmark NVARCHAR(150), sca_city NVARCHAR(100), sca_district NVARCHAR(100), sca_state NVARCHAR(60),
                      sca_pincode VARCHAR(6), sca_type VARCHAR(10), sca_default_yn CHAR(1));
    INSERT INTO @a
    SELECT ISNULL(sca_id, 0), LTRIM(RTRIM(sca_name)), LTRIM(RTRIM(sca_phone)), LTRIM(RTRIM(sca_line1)), NULLIF(LTRIM(RTRIM(sca_line2)), ''),
           NULLIF(LTRIM(RTRIM(sca_landmark)), ''), LTRIM(RTRIM(sca_city)), NULLIF(LTRIM(RTRIM(sca_district)), ''), LTRIM(RTRIM(sca_state)),
           LTRIM(RTRIM(sca_pincode)), CASE WHEN sca_type IN ('Home', 'Work', 'Other') THEN sca_type ELSE 'Home' END,
           CASE WHEN sca_default_yn = 'Y' THEN 'Y' ELSE 'N' END
    FROM OPENJSON(@json) WITH (sca_id INT, sca_name NVARCHAR(100), sca_phone VARCHAR(20), sca_line1 NVARCHAR(200), sca_line2 NVARCHAR(200),
         sca_landmark NVARCHAR(150), sca_city NVARCHAR(100), sca_district NVARCHAR(100), sca_state NVARCHAR(60), sca_pincode VARCHAR(10),
         sca_type VARCHAR(10), sca_default_yn CHAR(1));

    DECLARE @id INT = (SELECT sca_id FROM @a);
    IF EXISTS (SELECT 1 FROM @a WHERE ISNULL(sca_name, '') = '' OR ISNULL(sca_line1, '') = '' OR ISNULL(sca_city, '') = '' OR ISNULL(sca_state, '') = '')
    BEGIN SELECT 0 AS id, 'Please fill in name, address, city and state' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @a WHERE sca_pincode NOT LIKE '[1-9][0-9][0-9][0-9][0-9][0-9]')
    BEGIN SELECT 0 AS id, 'Enter a valid 6-digit PIN code' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @a WHERE REPLACE(REPLACE(REPLACE(sca_phone, ' ', ''), '-', ''), '+91', '') NOT LIKE '[6-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]')
    BEGIN SELECT 0 AS id, 'Enter a valid 10-digit mobile number' AS message; RETURN; END;
    IF @id > 0 AND NOT EXISTS (SELECT 1 FROM dbo.ShopCustomerAddresses WHERE sca_id = @id AND sca_customer = @customer AND sca_active_yn = 'Y')
    BEGIN SELECT 0 AS id, 'Address not found' AS message; RETURN; END;
    IF @id = 0 AND (SELECT COUNT(*) FROM dbo.ShopCustomerAddresses WHERE sca_customer = @customer AND sca_active_yn = 'Y') >= 20
    BEGIN SELECT 0 AS id, 'You can keep up to 20 addresses' AS message; RETURN; END;

    -- the first address is the default
    IF NOT EXISTS (SELECT 1 FROM dbo.ShopCustomerAddresses WHERE sca_customer = @customer AND sca_active_yn = 'Y' AND sca_default_yn = 'Y' AND sca_id <> @id)
        UPDATE @a SET sca_default_yn = 'Y';

    BEGIN TRAN;
    IF (SELECT sca_default_yn FROM @a) = 'Y'
        UPDATE dbo.ShopCustomerAddresses SET sca_default_yn = 'N' WHERE sca_customer = @customer AND sca_id <> @id AND sca_default_yn = 'Y';
    IF @id > 0
        UPDATE t SET sca_name = a.sca_name, sca_phone = REPLACE(REPLACE(a.sca_phone, ' ', ''), '-', ''), sca_line1 = a.sca_line1, sca_line2 = a.sca_line2,
               sca_landmark = a.sca_landmark, sca_city = a.sca_city, sca_district = a.sca_district, sca_state = a.sca_state, sca_pincode = a.sca_pincode,
               sca_type = a.sca_type, sca_default_yn = a.sca_default_yn, sca_upd_date = dbo.GetGulfTime()
        FROM dbo.ShopCustomerAddresses t JOIN @a a ON a.sca_id = t.sca_id;
    ELSE
    BEGIN
        INSERT INTO dbo.ShopCustomerAddresses (sca_customer, sca_name, sca_phone, sca_line1, sca_line2, sca_landmark, sca_city, sca_district,
                                               sca_state, sca_pincode, sca_type, sca_default_yn)
        SELECT @customer, sca_name, REPLACE(REPLACE(sca_phone, ' ', ''), '-', ''), sca_line1, sca_line2, sca_landmark, sca_city, sca_district,
               sca_state, sca_pincode, sca_type, sca_default_yn FROM @a;
        SET @id = CAST(SCOPE_IDENTITY() AS INT);
    END;
    COMMIT;
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- Soft delete (orders keep pointing at it); the newest remaining address becomes default if needed
CREATE OR ALTER PROCEDURE dbo.shopDeleteAddress @customer INT, @id INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.ShopCustomerAddresses SET sca_active_yn = 'N', sca_default_yn = 'N', sca_upd_date = dbo.GetGulfTime()
    WHERE sca_id = @id AND sca_customer = @customer AND sca_active_yn = 'Y';
    IF @@ROWCOUNT = 0 BEGIN SELECT 0 AS id, 'Address not found' AS message; RETURN; END;
    IF NOT EXISTS (SELECT 1 FROM dbo.ShopCustomerAddresses WHERE sca_customer = @customer AND sca_active_yn = 'Y' AND sca_default_yn = 'Y')
        UPDATE dbo.ShopCustomerAddresses SET sca_default_yn = 'Y'
        WHERE sca_id = (SELECT TOP 1 sca_id FROM dbo.ShopCustomerAddresses WHERE sca_customer = @customer AND sca_active_yn = 'Y' ORDER BY sca_id DESC);
    SELECT @id AS id, 'Success' AS message;
END;
GO

/* ============================== ERP: Shop Customers page ============================== */
CREATE OR ALTER PROCEDURE dbo.getShopCustomers @search NVARCHAR(100) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @q NVARCHAR(102) = '%' + LTRIM(RTRIM(ISNULL(@search, ''))) + '%';
    SELECT c.sc_id, c.sc_name, c.sc_username, c.sc_email, c.sc_email_verified_yn, c.sc_phone, c.sc_active_yn, c.sc_cre_date, c.sc_last_login,
           CASE WHEN c.sc_google_sub IS NULL THEN 'N' ELSE 'Y' END AS sc_google_linked,
           CASE WHEN c.sc_password_hash IS NULL THEN 'N' ELSE 'Y' END AS sc_has_password,
           CASE WHEN c.sc_locked_until > dbo.GetGulfTime() THEN 'Y' ELSE 'N' END AS sc_locked_yn,
           (SELECT COUNT(*) FROM dbo.ShopCustomerAddresses a WHERE a.sca_customer = c.sc_id AND a.sca_active_yn = 'Y') AS sc_address_count,
           d.sca_city AS sc_city, d.sca_state AS sc_state, d.sca_pincode AS sc_pincode
    FROM dbo.ShopCustomers c
    OUTER APPLY (SELECT TOP 1 sca_city, sca_state, sca_pincode FROM dbo.ShopCustomerAddresses a
                 WHERE a.sca_customer = c.sc_id AND a.sca_active_yn = 'Y' ORDER BY CASE WHEN a.sca_default_yn = 'Y' THEN 0 ELSE 1 END, a.sca_id DESC) d
    WHERE @q = '%%' OR c.sc_name LIKE @q OR c.sc_email LIKE @q OR c.sc_username LIKE @q OR c.sc_phone LIKE @q
    ORDER BY c.sc_id DESC;
END;
GO

-- Block / unblock (blocking also signs the customer out everywhere)
CREATE OR ALTER PROCEDURE dbo.setShopCustomerActive @id INT, @active CHAR(1)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.ShopCustomers
    SET sc_active_yn = CASE WHEN @active = 'N' THEN 'N' ELSE 'Y' END,
        sc_token_version = sc_token_version + CASE WHEN @active = 'N' THEN 1 ELSE 0 END,
        sc_failed_logins = 0, sc_locked_until = NULL, sc_upd_date = dbo.GetGulfTime()
    WHERE sc_id = @id;
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ============================== Menu: Online Shop > Shop Customers (Admin role 1) ============================== */
DECLARE @menuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Online Shop' AND m_parrent = 0 AND m_type = 'Menu');
IF @menuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Online Shop', '', 'fa-shopping-cart', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @menuId = CAST(SCOPE_IDENTITY() AS INT);
END;
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @menuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @menuId, 1, dbo.GetGulfTime());

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'shop-customers')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Shop Customers', 'shop-customers', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'shop-customers' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO
