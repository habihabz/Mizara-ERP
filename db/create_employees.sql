/*
    Employees (HR) — table, stored procedures, designation master data and menu registration.
    Page: mizara-erp.client/src/app/pages/employees  (route 'employees')
    API : EmployeeController -> IEmployee -> EmployeeRepository
    Safe to re-run.
*/
SET NOCOUNT ON;

IF OBJECT_ID('dbo.Employees', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.Employees
    (
        e_id                 INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Employees PRIMARY KEY,
        e_code               NVARCHAR(20)  NOT NULL,
        e_name               NVARCHAR(200) NOT NULL,
        e_designation        INT           NULL,      -- MasterData.md_id (md_type = 'Designation')
        e_shop               INT           NULL,      -- Shops.s_id
        e_country_code       NVARCHAR(10)  NULL,
        e_phone              NVARCHAR(50)  NULL,
        e_home_country_code  NVARCHAR(10)  NULL,
        e_home_phone         NVARCHAR(50)  NULL,
        e_email              NVARCHAR(200) NULL,
        e_nationality        NVARCHAR(100) NULL,
        e_join_date          DATE          NULL,
        e_pay_type           VARCHAR(10)   NOT NULL CONSTRAINT DF_Employees_PayType DEFAULT ('Fixed')
                                           CONSTRAINT CK_Employees_PayType CHECK (e_pay_type IN ('Fixed', 'Daily', 'Hourly')),
        e_salary             DECIMAL(18,2) NULL,      -- Fixed: monthly salary, Hourly: rate per hour
        e_aadhaar_no         VARCHAR(12)   NULL,      -- 12 digits, stored without spaces
        e_aadhaar_details    NVARCHAR(500) NULL,      -- name / address as per Aadhaar
        e_passport_no        NVARCHAR(30)  NULL,
        e_passport_expiry    DATE          NULL,
        e_visa_expiry        DATE          NULL,
        e_user               INT           NULL,      -- Users.u_id (optional ERP login)
        e_remarks            NVARCHAR(500) NULL,
        e_active_yn          CHAR(1)       NOT NULL CONSTRAINT DF_Employees_ActiveYn DEFAULT ('Y'),
        e_cre_by             INT           NULL,
        e_cre_date           DATETIME      NOT NULL CONSTRAINT DF_Employees_CreDate DEFAULT (dbo.GetGulfTime()),
        CONSTRAINT UQ_Employees_Code UNIQUE (e_code)
    );
END;
GO

-- Upgrade: pay type (Fixed monthly / Daily / Hourly) for databases created before it existed
IF COL_LENGTH('dbo.Employees', 'e_pay_type') IS NULL
BEGIN
    ALTER TABLE dbo.Employees ADD e_pay_type VARCHAR(10) NOT NULL
        CONSTRAINT DF_Employees_PayType DEFAULT ('Fixed') WITH VALUES;
    EXEC (N'ALTER TABLE dbo.Employees ADD CONSTRAINT CK_Employees_PayType CHECK (e_pay_type IN (''Fixed'', ''Daily'', ''Hourly''));');
END;
GO

-- Upgrade: Emirates ID replaced by Aadhaar; home phone added
IF COL_LENGTH('dbo.Employees', 'e_emirates_id') IS NOT NULL        ALTER TABLE dbo.Employees DROP COLUMN e_emirates_id;
IF COL_LENGTH('dbo.Employees', 'e_emirates_id_expiry') IS NOT NULL ALTER TABLE dbo.Employees DROP COLUMN e_emirates_id_expiry;
IF COL_LENGTH('dbo.Employees', 'e_aadhaar_no') IS NULL             ALTER TABLE dbo.Employees ADD e_aadhaar_no VARCHAR(12) NULL;
IF COL_LENGTH('dbo.Employees', 'e_aadhaar_details') IS NULL        ALTER TABLE dbo.Employees ADD e_aadhaar_details NVARCHAR(500) NULL;
IF COL_LENGTH('dbo.Employees', 'e_home_country_code') IS NULL      ALTER TABLE dbo.Employees ADD e_home_country_code NVARCHAR(10) NULL;
IF COL_LENGTH('dbo.Employees', 'e_home_phone') IS NULL             ALTER TABLE dbo.Employees ADD e_home_phone NVARCHAR(50) NULL;
GO

-- Other shops the staff member may work at (besides the home shop e_shop). Staff start their day only at one of these
-- (create_staff_self_service.sql); on the app they pick the shop when they have more than one.
IF OBJECT_ID('dbo.EmployeeShops', 'U') IS NULL
    CREATE TABLE dbo.EmployeeShops (
        es_id        INT IDENTITY(1,1) PRIMARY KEY,
        es_employee  INT NOT NULL CONSTRAINT FK_EmployeeShops_Employee REFERENCES dbo.Employees(e_id) ON DELETE CASCADE,
        es_shop      INT NOT NULL CONSTRAINT FK_EmployeeShops_Shop REFERENCES dbo.Shops(s_id),
        es_cre_by    INT NOT NULL CONSTRAINT DF_EmployeeShops_CreBy DEFAULT (1),
        es_cre_date  DATETIME NOT NULL CONSTRAINT DF_EmployeeShops_CreDate DEFAULT (dbo.GetGulfTime()),
        CONSTRAINT UQ_EmployeeShops UNIQUE (es_employee, es_shop)
    );
GO

/* ---------------- Procedures ---------------- */
CREATE OR ALTER PROCEDURE dbo.getEmployees
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.*,
           d.md_name                               AS e_designation_name,
           s.s_name                                AS e_shop_name,
           lu.u_username                           AS e_user_name,
           (SELECT STRING_AGG(CAST(es.es_shop AS VARCHAR(10)), ',') FROM dbo.EmployeeShops es WHERE es.es_employee = e.e_id AND es.es_shop <> ISNULL(e.e_shop, 0)) AS e_other_shops,
           (SELECT STRING_AGG(os.s_name, ', ') FROM dbo.EmployeeShops es JOIN dbo.Shops os ON os.s_id = es.es_shop WHERE es.es_employee = e.e_id AND es.es_shop <> ISNULL(e.e_shop, 0)) AS e_other_shop_names,
           CONCAT(cu.u_username, ' ', cu.u_name)   AS e_cre_by_name
    FROM Employees e
    LEFT JOIN MasterData d ON d.md_id = e.e_designation AND d.md_type = 'Designation'
    LEFT JOIN Shops      s ON s.s_id  = e.e_shop
    LEFT JOIN Users     lu ON lu.u_id = e.e_user
    LEFT JOIN Users     cu ON cu.u_id = e.e_cre_by
    ORDER BY e.e_active_yn DESC, e.e_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getEmployee @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.*,
           d.md_name                               AS e_designation_name,
           s.s_name                                AS e_shop_name,
           lu.u_username                           AS e_user_name,
           (SELECT STRING_AGG(CAST(es.es_shop AS VARCHAR(10)), ',') FROM dbo.EmployeeShops es WHERE es.es_employee = e.e_id AND es.es_shop <> ISNULL(e.e_shop, 0)) AS e_other_shops,
           (SELECT STRING_AGG(os.s_name, ', ') FROM dbo.EmployeeShops es JOIN dbo.Shops os ON os.s_id = es.es_shop WHERE es.es_employee = e.e_id AND es.es_shop <> ISNULL(e.e_shop, 0)) AS e_other_shop_names,
           CONCAT(cu.u_username, ' ', cu.u_name)   AS e_cre_by_name
    FROM Employees e
    LEFT JOIN MasterData d ON d.md_id = e.e_designation AND d.md_type = 'Designation'
    LEFT JOIN Shops      s ON s.s_id  = e.e_shop
    LEFT JOIN Users     lu ON lu.u_id = e.e_user
    LEFT JOIN Users     cu ON cu.u_id = e.e_cre_by
    WHERE e.e_id = @id;
END;
GO

/* Blank e_code on create -> next 'EMP0001' style code. */
CREATE OR ALTER PROCEDURE dbo.createOrUpdateEmployee
    @e_id                 INT,
    @e_code               NVARCHAR(20),
    @e_name               NVARCHAR(200),
    @e_designation        INT,
    @e_shop               INT,
    @e_country_code       NVARCHAR(10),
    @e_phone              NVARCHAR(50),
    @e_home_country_code  NVARCHAR(10),
    @e_home_phone         NVARCHAR(50),
    @e_email              NVARCHAR(200),
    @e_nationality        NVARCHAR(100),
    @e_join_date          DATE,
    @e_pay_type           VARCHAR(10),
    @e_salary             DECIMAL(18,2),
    @e_aadhaar_no         VARCHAR(20),
    @e_aadhaar_details    NVARCHAR(500),
    @e_passport_no        NVARCHAR(30),
    @e_passport_expiry    DATE,
    @e_visa_expiry        DATE,
    @e_user               INT,
    @e_remarks            NVARCHAR(500),
    @e_active_yn          CHAR(1),
    @e_cre_by             INT
AS
BEGIN
    SET NOCOUNT ON;

    SET @e_code         = NULLIF(LTRIM(RTRIM(@e_code)), '');
    SET @e_name         = NULLIF(LTRIM(RTRIM(@e_name)), '');
    SET @e_designation  = NULLIF(@e_designation, 0);
    SET @e_shop         = NULLIF(@e_shop, 0);
    SET @e_user         = NULLIF(@e_user, 0);
    SET @e_country_code = NULLIF(NULLIF(@e_country_code, ''), '0');
    SET @e_active_yn    = ISNULL(NULLIF(@e_active_yn, ''), 'Y');
    SET @e_pay_type     = ISNULL(NULLIF(@e_pay_type, ''), 'Fixed');
    SET @e_home_country_code = NULLIF(NULLIF(@e_home_country_code, ''), '0');
    SET @e_aadhaar_no   = NULLIF(REPLACE(REPLACE(LTRIM(RTRIM(@e_aadhaar_no)), ' ', ''), '-', ''), '');

    IF @e_aadhaar_no IS NOT NULL AND (LEN(@e_aadhaar_no) <> 12 OR @e_aadhaar_no LIKE '%[^0-9]%')
    BEGIN
        SELECT 0 AS id, 'Aadhaar number must be 12 digits' AS message;
        RETURN;
    END;

    IF @e_aadhaar_no IS NOT NULL AND EXISTS (SELECT 1 FROM Employees WHERE e_aadhaar_no = @e_aadhaar_no AND e_id <> ISNULL(@e_id, 0))
    BEGIN
        SELECT 0 AS id, 'This Aadhaar number is already used by another employee' AS message;
        RETURN;
    END;

    IF @e_pay_type NOT IN ('Fixed', 'Daily', 'Hourly')
    BEGIN
        SELECT 0 AS id, 'Pay type must be Fixed, Daily or Hourly' AS message;
        RETURN;
    END;

    IF @e_salary < 0
    BEGIN
        SELECT 0 AS id, 'Salary / daily / hourly rate cannot be negative' AS message;
        RETURN;
    END;

    IF @e_name IS NULL OR @e_designation IS NULL OR @e_shop IS NULL
    BEGIN
        SELECT 0 AS id, 'Please enter Name, Designation and Shop' AS message;
        RETURN;
    END;

    IF @e_code IS NOT NULL AND EXISTS (SELECT 1 FROM Employees WHERE e_code = @e_code AND e_id <> ISNULL(@e_id, 0))
    BEGIN
        SELECT 0 AS id, 'Employee code already exists' AS message;
        RETURN;
    END;

    IF @e_user IS NOT NULL AND EXISTS (SELECT 1 FROM Employees WHERE e_user = @e_user AND e_id <> ISNULL(@e_id, 0))
    BEGIN
        SELECT 0 AS id, 'This login user is already linked to another employee' AS message;
        RETURN;
    END;

    IF EXISTS (SELECT 1 FROM Employees WHERE e_id = @e_id)
    BEGIN
        UPDATE Employees
        SET e_code = ISNULL(@e_code, e_code),
            e_name = @e_name, e_designation = @e_designation, e_shop = @e_shop,
            e_country_code = @e_country_code, e_phone = @e_phone, e_email = @e_email,
            e_home_country_code = @e_home_country_code, e_home_phone = @e_home_phone,
            e_nationality = @e_nationality, e_join_date = @e_join_date,
            e_pay_type = @e_pay_type, e_salary = @e_salary,
            e_aadhaar_no = @e_aadhaar_no, e_aadhaar_details = @e_aadhaar_details,
            e_passport_no = @e_passport_no, e_passport_expiry = @e_passport_expiry,
            e_visa_expiry = @e_visa_expiry, e_user = @e_user, e_remarks = @e_remarks,
            e_active_yn = @e_active_yn
        WHERE e_id = @e_id;

        SELECT @e_id AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        IF @e_code IS NULL
            SELECT @e_code = CONCAT('EMP', RIGHT('0000' + CAST(ISNULL(MAX(e_id), 0) + 1 AS VARCHAR(10)), 4))
            FROM Employees;

        WHILE EXISTS (SELECT 1 FROM Employees WHERE e_code = @e_code)
            SET @e_code = CONCAT(@e_code, 'A');

        INSERT INTO Employees
            (e_code, e_name, e_designation, e_shop, e_country_code, e_phone, e_home_country_code, e_home_phone, e_email, e_nationality,
             e_join_date, e_pay_type, e_salary, e_aadhaar_no, e_aadhaar_details, e_passport_no, e_passport_expiry,
             e_visa_expiry, e_user, e_remarks, e_active_yn, e_cre_by, e_cre_date)
        VALUES
            (@e_code, @e_name, @e_designation, @e_shop, @e_country_code, @e_phone, @e_home_country_code, @e_home_phone, @e_email, @e_nationality,
             @e_join_date, @e_pay_type, @e_salary, @e_aadhaar_no, @e_aadhaar_details, @e_passport_no, @e_passport_expiry,
             @e_visa_expiry, @e_user, @e_remarks, @e_active_yn, @e_cre_by, dbo.GetGulfTime());

        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteEmployee @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM Employees WHERE e_id = @id)
    BEGIN
        DELETE FROM Employees WHERE e_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
        SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

/* ---------------- Designations (MasterData) ---------------- */
INSERT INTO dbo.MasterData (md_name, md_active_yn, md_type, md_cre_by, md_cre_date)
SELECT v.n, 'Y', 'Designation', 1, dbo.GetGulfTime()
FROM (VALUES ('Store Manager'), ('Sales Associate'), ('Cashier'), ('Beauty Advisor'),
             ('Jewellery Consultant'), ('Perfume Consultant'), ('Storekeeper')) v(n)
WHERE NOT EXISTS (SELECT 1 FROM dbo.MasterData WHERE md_type = 'Designation' AND md_name = v.n);
GO

/* ---------------- Menu: HR > Employees (granted to Admin role 1) ---------------- */
DECLARE @hrMenuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');

IF @hrMenuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('HR', '', 'fa-id-badge', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @hrMenuId = CAST(SCOPE_IDENTITY() AS INT);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @hrMenuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @hrMenuId, 1, dbo.GetGulfTime());

DECLARE @empMenuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_link = 'employees');

IF @empMenuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Employees', 'employees', '', @hrMenuId, 'MenuItem', 1, dbo.GetGulfTime());
    SET @empMenuId = CAST(SCOPE_IDENTITY() AS INT);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @empMenuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @empMenuId, 1, dbo.GetGulfTime());
GO

/* Other shops the staff member may work at: @shops = comma separated Shops.s_id (the home shop is ignored). */
CREATE OR ALTER PROCEDURE dbo.saveEmployeeShops
    @employee INT,
    @shops    NVARCHAR(500) = '',
    @user     INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE e_id = @employee) BEGIN SELECT 0 AS id, 'Employee not found' AS message; RETURN; END
    DECLARE @ids TABLE (id INT PRIMARY KEY);
    INSERT INTO @ids (id)
    SELECT DISTINCT s.s_id
    FROM dbo.SplitString(REPLACE(REPLACE(REPLACE(ISNULL(@shops, ''), CHAR(13), ','), CHAR(10), ','), CHAR(9), ',')) x
    JOIN dbo.Shops s ON s.s_id = TRY_CAST(LTRIM(RTRIM(x.Item)) AS INT)
    WHERE s.s_id <> ISNULL((SELECT e_shop FROM dbo.Employees WHERE e_id = @employee), 0);

    DELETE FROM dbo.EmployeeShops WHERE es_employee = @employee AND es_shop NOT IN (SELECT id FROM @ids);
    INSERT INTO dbo.EmployeeShops (es_employee, es_shop, es_cre_by)
    SELECT @employee, id, @user FROM @ids WHERE id NOT IN (SELECT es_shop FROM dbo.EmployeeShops WHERE es_employee = @employee);
    SELECT @employee AS id, 'Shops saved' AS message;
END;
GO
