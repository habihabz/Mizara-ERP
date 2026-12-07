-- ============================================================
-- Constants Configuration Module (Table, Seed, SPs, Menu)
-- ============================================================

IF NOT EXISTS (SELECT 1 FROM sys.tables WHERE name = 'Constants' AND schema_id = SCHEMA_ID('dbo'))
BEGIN
    CREATE TABLE dbo.Constants (
        cn_id INT IDENTITY(1,1) PRIMARY KEY,
        cn_key VARCHAR(100) NOT NULL UNIQUE,
        cn_name NVARCHAR(150) NOT NULL,
        cn_value_type VARCHAR(30) NOT NULL CONSTRAINT DF_Constants_ValueType DEFAULT ('Text'),
        cn_value NVARCHAR(500) NULL,
        cn_description NVARCHAR(500) NULL,
        cn_cre_by INT NOT NULL,
        cn_cre_date DATETIME NOT NULL CONSTRAINT DF_Constants_CreDate DEFAULT (dbo.GetGulfTime()),
        cn_upd_by INT NULL,
        cn_upd_date DATETIME NULL
    );
END;
GO

-- Seed initial constant: Month Closing Date (defaults to previous month end in Gulf Time)
IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE UPPER(TRIM(cn_key)) = 'MONTH_CLOSING_DATE')
BEGIN
    INSERT INTO dbo.Constants (
        cn_key,
        cn_name,
        cn_value_type,
        cn_value,
        cn_description,
        cn_cre_by,
        cn_cre_date
    )
    VALUES (
        'MONTH_CLOSING_DATE',
        'Month Closing Date',
        'Date',
        CONVERT(VARCHAR(10), EOMONTH(DATEADD(MONTH, -1, dbo.GetGulfTime())), 23),
        'Cutoff closing date for monthly operations and reporting',
        1,
        dbo.GetGulfTime()
    );
END;
GO

CREATE OR ALTER PROC dbo.getConstants
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        c.cn_id,
        c.cn_key,
        c.cn_name,
        c.cn_value_type,
        c.cn_value,
        c.cn_description,
        c.cn_cre_by,
        CONCAT(ISNULL(cu.u_username, ''), ' ', ISNULL(cu.u_name, '')) AS cn_cre_by_name,
        c.cn_cre_date,
        c.cn_upd_by,
        CASE
            WHEN c.cn_upd_by IS NOT NULL THEN CONCAT(ISNULL(uu.u_username, ''), ' ', ISNULL(uu.u_name, ''))
            ELSE ''
        END AS cn_upd_by_name,
        c.cn_upd_date
    FROM dbo.Constants c
    LEFT JOIN dbo.Users cu ON cu.u_id = c.cn_cre_by
    LEFT JOIN dbo.Users uu ON uu.u_id = c.cn_upd_by
    ORDER BY c.cn_id;
END;
GO

CREATE OR ALTER PROC dbo.getConstant
    @id INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        c.cn_id,
        c.cn_key,
        c.cn_name,
        c.cn_value_type,
        c.cn_value,
        c.cn_description,
        c.cn_cre_by,
        CONCAT(ISNULL(cu.u_username, ''), ' ', ISNULL(cu.u_name, '')) AS cn_cre_by_name,
        c.cn_cre_date,
        c.cn_upd_by,
        CASE
            WHEN c.cn_upd_by IS NOT NULL THEN CONCAT(ISNULL(uu.u_username, ''), ' ', ISNULL(uu.u_name, ''))
            ELSE ''
        END AS cn_upd_by_name,
        c.cn_upd_date
    FROM dbo.Constants c
    LEFT JOIN dbo.Users cu ON cu.u_id = c.cn_cre_by
    LEFT JOIN dbo.Users uu ON uu.u_id = c.cn_upd_by
    WHERE c.cn_id = @id;
END;
GO

CREATE OR ALTER PROC dbo.getConstantByKey
    @key VARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        c.cn_id,
        c.cn_key,
        c.cn_name,
        c.cn_value_type,
        c.cn_value,
        c.cn_description,
        c.cn_cre_by,
        CONCAT(ISNULL(cu.u_username, ''), ' ', ISNULL(cu.u_name, '')) AS cn_cre_by_name,
        c.cn_cre_date,
        c.cn_upd_by,
        CASE
            WHEN c.cn_upd_by IS NOT NULL THEN CONCAT(ISNULL(uu.u_username, ''), ' ', ISNULL(uu.u_name, ''))
            ELSE ''
        END AS cn_upd_by_name,
        c.cn_upd_date
    FROM dbo.Constants c
    LEFT JOIN dbo.Users cu ON cu.u_id = c.cn_cre_by
    LEFT JOIN dbo.Users uu ON uu.u_id = c.cn_upd_by
    WHERE UPPER(TRIM(c.cn_key)) = UPPER(TRIM(@key));
END;
GO

CREATE OR ALTER PROC dbo.createOrUpdateConstant
    @cn_id INT,
    @cn_key VARCHAR(100),
    @cn_name NVARCHAR(150),
    @cn_value_type VARCHAR(30),
    @cn_value NVARCHAR(500),
    @cn_description NVARCHAR(500),
    @cn_cre_by INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @normalizedKey VARCHAR(100) = UPPER(REPLACE(TRIM(ISNULL(@cn_key, '')), ' ', '_'));
    DECLARE @cleanName NVARCHAR(150) = TRIM(ISNULL(@cn_name, ''));
    DECLARE @cleanType VARCHAR(30) = CASE WHEN TRIM(ISNULL(@cn_value_type, '')) = '' THEN 'Text' ELSE TRIM(@cn_value_type) END;

    IF @normalizedKey = ''
    BEGIN
        SELECT 0 AS id, 'Constant Key is required' AS message;
        RETURN;
    END;

    IF @cleanName = ''
    BEGIN
        SELECT 0 AS id, 'Constant Name is required' AS message;
        RETURN;
    END;

    IF EXISTS (SELECT 1 FROM dbo.Constants WHERE UPPER(TRIM(cn_key)) = @normalizedKey AND cn_id <> @cn_id)
    BEGIN
        SELECT 0 AS id, 'Constant Key already exists' AS message;
        RETURN;
    END;

    IF EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_id = @cn_id)
    BEGIN
        UPDATE dbo.Constants
        SET
            cn_key = @normalizedKey,
            cn_name = @cleanName,
            cn_value_type = @cleanType,
            cn_value = @cn_value,
            cn_description = @cn_description,
            cn_upd_by = @cn_cre_by,
            cn_upd_date = dbo.GetGulfTime()
        WHERE cn_id = @cn_id;

        SELECT @cn_id AS id, 'Success' AS message;
        RETURN;
    END;

    INSERT INTO dbo.Constants (
        cn_key,
        cn_name,
        cn_value_type,
        cn_value,
        cn_description,
        cn_cre_by,
        cn_cre_date
    )
    VALUES (
        @normalizedKey,
        @cleanName,
        @cleanType,
        @cn_value,
        @cn_description,
        @cn_cre_by,
        dbo.GetGulfTime()
    );

    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROC dbo.deleteConstant
    @id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_id = @id)
    BEGIN
        SELECT 0 AS id, 'Constant not found' AS message;
        RETURN;
    END;

    DELETE FROM dbo.Constants WHERE cn_id = @id;
    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROC dbo.updateConstantValue
    @cn_id INT,
    @cn_value NVARCHAR(500),
    @cn_upd_by INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_id = @cn_id)
    BEGIN
        SELECT 0 AS id, 'Constant not found' AS message;
        RETURN;
    END;

    UPDATE dbo.Constants
    SET
        cn_value = @cn_value,
        cn_upd_by = @cn_upd_by,
        cn_upd_date = dbo.GetGulfTime()
    WHERE cn_id = @cn_id;

    SELECT @cn_id AS id, 'Success' AS message;
END;
GO

-- Ensure 'Config' parent menu exists and register 'Constants' under it
DECLARE @configMenuId INT;
SELECT TOP 1 @configMenuId = m_id
FROM dbo.Menus
WHERE m_name IN ('Config', 'Configuration')
  AND m_parrent = 0
  AND m_type = 'Menu';

IF @configMenuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Config', '', 'fa-sliders', 0, 'Menu', 1, dbo.GetGulfTime());

    SET @configMenuId = CAST(SCOPE_IDENTITY() AS INT);

    IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @configMenuId)
    BEGIN
        INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
        VALUES (1, @configMenuId, 1, dbo.GetGulfTime());
    END;
END;

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'constants')
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Constants', 'constants', '', @configMenuId, 'MenuItem', 1, dbo.GetGulfTime());

    DECLARE @constantsMenuId INT = CAST(SCOPE_IDENTITY() AS INT);

    IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @constantsMenuId)
    BEGIN
        INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
        VALUES (1, @constantsMenuId, 1, dbo.GetGulfTime());
    END;
END;
GO
