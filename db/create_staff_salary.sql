-- =============================================================
-- Staff salary: salary advances, staff purchases (till bills) and the monthly salary sheet
--   * Pay types: Fixed (e_salary = month), Daily (e_salary = per day present), Hourly (e_salary = per hour).
--   * SalaryAdvances  (sa_)  money given to staff before pay day, deducted from that month's salary.
--   * StaffPurchases  (stp_) goods staff bought in the shop on credit; stp_bill_no / stp_bill_id point at the
--     Qbizo till bill (SalesHeader.VoucherNumber / TransactionID) so the bill can be opened. One bill is
--     deducted once only.
--   * SalaryAdditions (sad_) incentives and bonuses, added to that month's salary and paid with it.
--   * *_month = first day of the salary month the amount is deducted from / added to (default: month of the date).
--   * getSalarySheet: gross (Fixed salary / days x rate / hours x rate) + incentives + bonus - advances - purchases = net.
-- Re-runnable.
-- =============================================================
SET QUOTED_IDENTIFIER ON;
GO

-- ─── Pay type Daily (older databases) ────────────────────────
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_Employees_PayType'
           AND definition NOT LIKE '%Daily%')
BEGIN
    ALTER TABLE dbo.Employees DROP CONSTRAINT CK_Employees_PayType;
    ALTER TABLE dbo.Employees ADD CONSTRAINT CK_Employees_PayType CHECK (e_pay_type IN ('Fixed', 'Daily', 'Hourly'));
END
GO

-- ─── Tables ──────────────────────────────────────────────────
IF OBJECT_ID('dbo.SalaryAdvances', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.SalaryAdvances (
        sa_id            INT IDENTITY(1,1) PRIMARY KEY,
        sa_employee      INT NOT NULL CONSTRAINT FK_SalaryAdvances_Employee REFERENCES dbo.Employees(e_id),
        sa_date          DATE NOT NULL,
        sa_month         DATE NOT NULL,
        sa_amount        DECIMAL(18,2) NOT NULL CONSTRAINT CK_SalaryAdvances_Amount CHECK (sa_amount > 0),
        sa_payment_mode  VARCHAR(10) NOT NULL CONSTRAINT DF_SalaryAdvances_Mode DEFAULT ('Cash')
                         CONSTRAINT CK_SalaryAdvances_Mode CHECK (sa_payment_mode IN ('Cash', 'Bank')),
        sa_account       INT NULL CONSTRAINT FK_SalaryAdvances_Account REFERENCES dbo.BankAccounts(ba_id),
        sa_remarks       NVARCHAR(500) NULL,
        sa_cre_by        INT NOT NULL,
        sa_cre_date      DATETIME NOT NULL CONSTRAINT DF_SalaryAdvances_CreDate DEFAULT (dbo.GetGulfTime()),
        sa_upd_by        INT NULL,
        sa_upd_date      DATETIME NULL
    );
    CREATE INDEX IX_SalaryAdvances_Employee_Month ON dbo.SalaryAdvances (sa_employee, sa_month);
END
GO

IF OBJECT_ID('dbo.StaffPurchases', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.StaffPurchases (
        stp_id           INT IDENTITY(1,1) PRIMARY KEY,
        stp_employee     INT NOT NULL CONSTRAINT FK_StaffPurchases_Employee REFERENCES dbo.Employees(e_id),
        stp_date         DATE NOT NULL,
        stp_month        DATE NOT NULL,
        stp_bill_no      NVARCHAR(30) NULL,
        stp_bill_id      BIGINT NULL,
        stp_amount       DECIMAL(18,2) NOT NULL CONSTRAINT CK_StaffPurchases_Amount CHECK (stp_amount > 0),
        stp_remarks      NVARCHAR(500) NULL,
        stp_cre_by       INT NOT NULL,
        stp_cre_date     DATETIME NOT NULL CONSTRAINT DF_StaffPurchases_CreDate DEFAULT (dbo.GetGulfTime()),
        stp_upd_by       INT NULL,
        stp_upd_date     DATETIME NULL
    );
    CREATE INDEX IX_StaffPurchases_Employee_Month ON dbo.StaffPurchases (stp_employee, stp_month);
    CREATE UNIQUE INDEX UX_StaffPurchases_BillNo ON dbo.StaffPurchases (stp_bill_no) WHERE stp_bill_no IS NOT NULL;
END
GO

-- Incentives (e.g. sales target reached) and bonuses (festival, yearly) added to the salary of sad_month and paid with it.
IF OBJECT_ID('dbo.SalaryAdditions', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.SalaryAdditions (
        sad_id           INT IDENTITY(1,1) PRIMARY KEY,
        sad_employee     INT NOT NULL CONSTRAINT FK_SalaryAdditions_Employee REFERENCES dbo.Employees(e_id),
        sad_type         VARCHAR(10) NOT NULL CONSTRAINT CK_SalaryAdditions_Type CHECK (sad_type IN ('Incentive', 'Bonus')),
        sad_date         DATE NOT NULL,
        sad_month        DATE NOT NULL,
        sad_amount       DECIMAL(18,2) NOT NULL CONSTRAINT CK_SalaryAdditions_Amount CHECK (sad_amount > 0),
        sad_remarks      NVARCHAR(500) NULL,
        sad_cre_by       INT NOT NULL,
        sad_cre_date     DATETIME NOT NULL CONSTRAINT DF_SalaryAdditions_CreDate DEFAULT (dbo.GetGulfTime()),
        sad_upd_by       INT NULL,
        sad_upd_date     DATETIME NULL
    );
    CREATE INDEX IX_SalaryAdditions_Employee_Month ON dbo.SalaryAdditions (sad_employee, sad_month);
END
GO

-- money book: pot a cash advance was paid from (NULL = cash box of the staff member's shop) and the notes handed over JSON [{t,d,c}]
IF COL_LENGTH('dbo.SalaryAdvances', 'sa_pot') IS NULL ALTER TABLE dbo.SalaryAdvances ADD sa_pot INT NULL;
IF COL_LENGTH('dbo.SalaryAdvances', 'sa_denoms') IS NULL ALTER TABLE dbo.SalaryAdvances ADD sa_denoms NVARCHAR(MAX) NULL;
GO

-- ─── Salary advances ─────────────────────────────────────────
-- @month: any date in the salary month (NULL = all); @employee / @shop 0 = all
CREATE OR ALTER PROCEDURE dbo.getSalaryAdvances
    @employee INT  = 0,
    @shop     INT  = 0,
    @month    DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @m DATE = CASE WHEN @month IS NULL THEN NULL ELSE DATEFROMPARTS(YEAR(@month), MONTH(@month), 1) END;
    SELECT sa.sa_id, sa.sa_employee, e.e_code AS sa_employee_code, e.e_name AS sa_employee_name,
           sa.sa_date, sa.sa_month, sa.sa_amount, sa.sa_payment_mode, sa.sa_account, ba.ba_name AS sa_account_name,
           sa.sa_remarks, sa.sa_cre_by, u.u_name AS sa_cre_by_name, sa.sa_cre_date, sa.sa_pot, mp.mp_name AS sa_pot_name, sa.sa_denoms
    FROM dbo.SalaryAdvances sa
    INNER JOIN dbo.Employees e ON e.e_id = sa.sa_employee
    LEFT  JOIN dbo.BankAccounts ba ON ba.ba_id = sa.sa_account
    LEFT  JOIN dbo.MoneyPots mp ON mp.mp_id = sa.sa_pot
    LEFT  JOIN dbo.Users u ON u.u_id = sa.sa_cre_by
    WHERE (@employee = 0 OR sa.sa_employee = @employee)
      AND (@shop = 0 OR e.e_shop = @shop)
      AND (@m IS NULL OR sa.sa_month = @m)
    ORDER BY sa.sa_date DESC, sa.sa_id DESC;
END
GO

-- Cash: @sa_pot = money book pot (a pot of the staff member's shop), @sa_denoms = notes handed over (cash pots only), total = @sa_amount.
-- Notes are needed for a cash pot, except when an older entry without notes is edited and its amount stays the same.
-- @sa_pot NULL = older app: the saved pot is kept, and the saved notes while the amount is the same.
CREATE OR ALTER PROCEDURE dbo.createOrUpdateSalaryAdvance
    @sa_id            INT,
    @sa_employee      INT,
    @sa_date          DATE,
    @sa_month         DATE = NULL,
    @sa_amount        DECIMAL(18,2),
    @sa_payment_mode  VARCHAR(10) = 'Cash',
    @sa_account       INT = NULL,
    @sa_remarks       NVARCHAR(500) = '',
    @user             INT,
    @sa_pot           INT = NULL,
    @sa_denoms        NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @sa_payment_mode = ISNULL(NULLIF(@sa_payment_mode, ''), 'Cash');
    SET @sa_account = CASE WHEN @sa_payment_mode = 'Bank' THEN NULLIF(@sa_account, 0) ELSE NULL END;
    SET @sa_month = DATEFROMPARTS(YEAR(ISNULL(@sa_month, @sa_date)), MONTH(ISNULL(@sa_month, @sa_date)), 1);

    IF NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE e_id = @sa_employee)
    BEGIN SELECT 0 AS id, 'Please select a staff member' AS message; RETURN; END
    IF @sa_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END
    IF ISNULL(@sa_amount, 0) <= 0
    BEGIN SELECT 0 AS id, 'Amount must be more than zero' AS message; RETURN; END
    IF @sa_payment_mode NOT IN ('Cash', 'Bank')
    BEGIN SELECT 0 AS id, 'Paid by must be Cash or Bank' AS message; RETURN; END
    IF @sa_payment_mode = 'Bank' AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @sa_account)
    BEGIN SELECT 0 AS id, 'Please select the bank account' AS message; RETURN; END
    IF dbo.fn_salaryReleased(@sa_employee, @sa_month) = 'Y'
       OR EXISTS (SELECT 1 FROM dbo.SalaryAdvances WHERE sa_id = @sa_id AND dbo.fn_salaryReleased(sa_employee, sa_month) = 'Y')
    BEGIN SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message; RETURN; END

    DECLARE @shop INT = (SELECT e_shop FROM dbo.Employees WHERE e_id = @sa_employee), @potType VARCHAR(10);
    SET @sa_pot = NULLIF(@sa_pot, 0);
    IF @sa_payment_mode = 'Bank'
        SELECT @sa_pot = NULL, @sa_denoms = NULL;
    ELSE IF @sa_pot IS NULL
    BEGIN
        SET @sa_denoms = NULL;
        SELECT @sa_pot = a.sa_pot, @sa_denoms = CASE WHEN a.sa_amount = @sa_amount THEN a.sa_denoms END
        FROM dbo.SalaryAdvances a JOIN dbo.MoneyPots p ON p.mp_id = a.sa_pot
        WHERE a.sa_id = @sa_id AND a.sa_payment_mode = 'Cash' AND (@shop IS NULL OR p.mp_shop = @shop);
    END
    ELSE
    BEGIN
        SELECT @potType = mp_type FROM dbo.MoneyPots WHERE mp_id = @sa_pot AND mp_type <> 'Bank' AND (@shop IS NULL OR mp_shop = @shop);
        IF @potType IS NULL
        BEGIN SELECT 0 AS id, 'Please choose a money book pot of the staff member''s shop' AS message; RETURN; END
        -- whole positive counts, one row per note
        SET @sa_denoms = CASE WHEN ISJSON(@sa_denoms) = 1 THEN
            (SELECT j.t, j.d, SUM(j.c) AS c FROM OPENJSON(@sa_denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
             WHERE j.c > 0 AND j.d > 0 AND j.t IN ('N', 'C') GROUP BY j.t, j.d FOR JSON PATH) END;
        IF @sa_denoms IS NOT NULL
        BEGIN
            IF @potType NOT IN ('Cash', 'Change', 'Petty', 'Savings')
            BEGIN SELECT 0 AS id, 'Notes can be counted only for a cash pot' AS message; RETURN; END
            DECLARE @notes DECIMAL(18,2) = (SELECT SUM(j.d * j.c) FROM OPENJSON(@sa_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j);
            IF @notes <> @sa_amount
            BEGIN SELECT 0 AS id, CONCAT('The notes (', @notes, ') must add up to the advance (', @sa_amount, ')') AS message; RETURN; END
        END
        ELSE IF @potType IN ('Cash', 'Change', 'Petty', 'Savings')
             AND NOT EXISTS (SELECT 1 FROM dbo.SalaryAdvances WHERE sa_id = @sa_id AND sa_denoms IS NULL AND sa_payment_mode = 'Cash' AND sa_amount = @sa_amount)
        BEGIN SELECT 0 AS id, 'Please enter the notes paid' AS message; RETURN; END
    END

    IF ISNULL(@sa_id, 0) = 0
    BEGIN
        INSERT INTO dbo.SalaryAdvances (sa_employee, sa_date, sa_month, sa_amount, sa_payment_mode, sa_account, sa_remarks, sa_cre_by, sa_pot, sa_denoms)
        VALUES (@sa_employee, @sa_date, @sa_month, @sa_amount, @sa_payment_mode, @sa_account, NULLIF(@sa_remarks, ''), @user, @sa_pot, @sa_denoms);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Advance saved — deducted from ' + FORMAT(@sa_month, 'MMMM yyyy') + ' salary' AS message;
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.SalaryAdvances WHERE sa_id = @sa_id)
        BEGIN SELECT 0 AS id, 'Advance not found' AS message; RETURN; END
        UPDATE dbo.SalaryAdvances
        SET sa_employee = @sa_employee, sa_date = @sa_date, sa_month = @sa_month, sa_amount = @sa_amount,
            sa_payment_mode = @sa_payment_mode, sa_account = @sa_account, sa_remarks = NULLIF(@sa_remarks, ''),
            sa_pot = @sa_pot, sa_denoms = @sa_denoms, sa_upd_by = @user, sa_upd_date = dbo.GetGulfTime()
        WHERE sa_id = @sa_id;
        SELECT @sa_id AS id, 'Advance updated — deducted from ' + FORMAT(@sa_month, 'MMMM yyyy') + ' salary' AS message;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.deleteSalaryAdvance @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.SalaryAdvances WHERE sa_id = @id AND dbo.fn_salaryReleased(sa_employee, sa_month) = 'Y')
    BEGIN SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message; RETURN; END
    DELETE FROM dbo.SalaryAdvances WHERE sa_id = @id;
    IF @@ROWCOUNT = 0 SELECT 0 AS id, 'Advance not found' AS message;
    ELSE SELECT @id AS id, 'Advance deleted' AS message;
END
GO

-- ─── Staff purchases ─────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.getStaffPurchases
    @employee INT  = 0,
    @shop     INT  = 0,
    @month    DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @m DATE = CASE WHEN @month IS NULL THEN NULL ELSE DATEFROMPARTS(YEAR(@month), MONTH(@month), 1) END;
    SELECT stp.stp_id, stp.stp_employee, e.e_code AS stp_employee_code, e.e_name AS stp_employee_name,
           stp.stp_date, stp.stp_month, stp.stp_bill_no, stp.stp_bill_id, stp.stp_amount, stp.stp_remarks,
           stp.stp_cre_by, u.u_name AS stp_cre_by_name, stp.stp_cre_date
    FROM dbo.StaffPurchases stp
    INNER JOIN dbo.Employees e ON e.e_id = stp.stp_employee
    LEFT  JOIN dbo.Users u ON u.u_id = stp.stp_cre_by
    WHERE (@employee = 0 OR stp.stp_employee = @employee)
      AND (@shop = 0 OR e.e_shop = @shop)
      AND (@m IS NULL OR stp.stp_month = @m)
    ORDER BY stp.stp_date DESC, stp.stp_id DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateStaffPurchase
    @stp_id        INT,
    @stp_employee  INT,
    @stp_date      DATE,
    @stp_month     DATE = NULL,
    @stp_bill_no   NVARCHAR(30) = NULL,
    @stp_bill_id   BIGINT = NULL,
    @stp_amount    DECIMAL(18,2),
    @stp_remarks   NVARCHAR(500) = '',
    @user          INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @stp_bill_no = NULLIF(LTRIM(RTRIM(@stp_bill_no)), '');
    SET @stp_bill_id = CASE WHEN @stp_bill_no IS NULL THEN NULL ELSE NULLIF(@stp_bill_id, 0) END;
    SET @stp_month = DATEFROMPARTS(YEAR(ISNULL(@stp_month, @stp_date)), MONTH(ISNULL(@stp_month, @stp_date)), 1);

    IF NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE e_id = @stp_employee)
    BEGIN SELECT 0 AS id, 'Please select a staff member' AS message; RETURN; END
    IF @stp_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END
    IF ISNULL(@stp_amount, 0) <= 0
    BEGIN SELECT 0 AS id, 'Amount must be more than zero' AS message; RETURN; END
    IF dbo.fn_salaryReleased(@stp_employee, @stp_month) = 'Y'
       OR EXISTS (SELECT 1 FROM dbo.StaffPurchases WHERE stp_id = @stp_id AND dbo.fn_salaryReleased(stp_employee, stp_month) = 'Y')
    BEGIN SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message; RETURN; END
    IF @stp_bill_no IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.StaffPurchases WHERE stp_bill_no = @stp_bill_no AND stp_id <> ISNULL(@stp_id, 0))
    BEGIN
        SELECT 0 AS id, 'Bill ' + @stp_bill_no + ' is already entered for '
               + (SELECT TOP 1 e.e_name + ' (' + FORMAT(s.stp_month, 'MMMM yyyy') + ' salary)'
                  FROM dbo.StaffPurchases s JOIN dbo.Employees e ON e.e_id = s.stp_employee WHERE s.stp_bill_no = @stp_bill_no) AS message;
        RETURN;
    END

    IF ISNULL(@stp_id, 0) = 0
    BEGIN
        INSERT INTO dbo.StaffPurchases (stp_employee, stp_date, stp_month, stp_bill_no, stp_bill_id, stp_amount, stp_remarks, stp_cre_by)
        VALUES (@stp_employee, @stp_date, @stp_month, @stp_bill_no, @stp_bill_id, @stp_amount, NULLIF(@stp_remarks, ''), @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Staff purchase saved — deducted from ' + FORMAT(@stp_month, 'MMMM yyyy') + ' salary' AS message;
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.StaffPurchases WHERE stp_id = @stp_id)
        BEGIN SELECT 0 AS id, 'Staff purchase not found' AS message; RETURN; END
        UPDATE dbo.StaffPurchases
        SET stp_employee = @stp_employee, stp_date = @stp_date, stp_month = @stp_month, stp_bill_no = @stp_bill_no,
            stp_bill_id = @stp_bill_id, stp_amount = @stp_amount, stp_remarks = NULLIF(@stp_remarks, ''),
            stp_upd_by = @user, stp_upd_date = dbo.GetGulfTime()
        WHERE stp_id = @stp_id;
        SELECT @stp_id AS id, 'Staff purchase updated — deducted from ' + FORMAT(@stp_month, 'MMMM yyyy') + ' salary' AS message;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.deleteStaffPurchase @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.StaffPurchases WHERE stp_id = @id AND dbo.fn_salaryReleased(stp_employee, stp_month) = 'Y')
    BEGIN SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message; RETURN; END
    DELETE FROM dbo.StaffPurchases WHERE stp_id = @id;
    IF @@ROWCOUNT = 0 SELECT 0 AS id, 'Staff purchase not found' AS message;
    ELSE SELECT @id AS id, 'Staff purchase deleted' AS message;
END
GO

-- ─── Incentives & bonus ──────────────────────────────────────
-- @month: any date in the salary month (NULL = all); @employee / @shop 0 = all; @type '' = both
CREATE OR ALTER PROCEDURE dbo.getSalaryAdditions
    @employee INT  = 0,
    @shop     INT  = 0,
    @month    DATE = NULL,
    @type     VARCHAR(10) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @m DATE = CASE WHEN @month IS NULL THEN NULL ELSE DATEFROMPARTS(YEAR(@month), MONTH(@month), 1) END;
    SELECT x.sad_id, x.sad_employee, e.e_code AS sad_employee_code, e.e_name AS sad_employee_name, x.sad_type,
           x.sad_date, x.sad_month, x.sad_amount, x.sad_remarks, x.sad_cre_by, u.u_name AS sad_cre_by_name, x.sad_cre_date
    FROM dbo.SalaryAdditions x
    INNER JOIN dbo.Employees e ON e.e_id = x.sad_employee
    LEFT  JOIN dbo.Users u ON u.u_id = x.sad_cre_by
    WHERE (@employee = 0 OR x.sad_employee = @employee)
      AND (@shop = 0 OR e.e_shop = @shop)
      AND (@m IS NULL OR x.sad_month = @m)
      AND (ISNULL(@type, '') = '' OR x.sad_type = @type)
    ORDER BY x.sad_date DESC, x.sad_id DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateSalaryAddition
    @sad_id       INT,
    @sad_employee INT,
    @sad_type     VARCHAR(10),
    @sad_date     DATE,
    @sad_month    DATE = NULL,
    @sad_amount   DECIMAL(18,2),
    @sad_remarks  NVARCHAR(500) = '',
    @user         INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @sad_month = DATEFROMPARTS(YEAR(ISNULL(@sad_month, @sad_date)), MONTH(ISNULL(@sad_month, @sad_date)), 1);

    IF NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE e_id = @sad_employee)
    BEGIN SELECT 0 AS id, 'Please select a staff member' AS message; RETURN; END
    IF ISNULL(@sad_type, '') NOT IN ('Incentive', 'Bonus')
    BEGIN SELECT 0 AS id, 'Choose Incentive or Bonus' AS message; RETURN; END
    IF @sad_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END
    IF ISNULL(@sad_amount, 0) <= 0
    BEGIN SELECT 0 AS id, 'Amount must be more than zero' AS message; RETURN; END
    IF dbo.fn_salaryReleased(@sad_employee, @sad_month) = 'Y'
       OR EXISTS (SELECT 1 FROM dbo.SalaryAdditions WHERE sad_id = @sad_id AND dbo.fn_salaryReleased(sad_employee, sad_month) = 'Y')
    BEGIN SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message; RETURN; END

    IF ISNULL(@sad_id, 0) = 0
    BEGIN
        INSERT INTO dbo.SalaryAdditions (sad_employee, sad_type, sad_date, sad_month, sad_amount, sad_remarks, sad_cre_by)
        VALUES (@sad_employee, @sad_type, @sad_date, @sad_month, @sad_amount, NULLIF(@sad_remarks, ''), @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, @sad_type + ' saved — added to ' + FORMAT(@sad_month, 'MMMM yyyy') + ' salary' AS message;
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.SalaryAdditions WHERE sad_id = @sad_id)
        BEGIN SELECT 0 AS id, 'Entry not found' AS message; RETURN; END
        UPDATE dbo.SalaryAdditions
        SET sad_employee = @sad_employee, sad_type = @sad_type, sad_date = @sad_date, sad_month = @sad_month, sad_amount = @sad_amount,
            sad_remarks = NULLIF(@sad_remarks, ''), sad_upd_by = @user, sad_upd_date = dbo.GetGulfTime()
        WHERE sad_id = @sad_id;
        SELECT @sad_id AS id, @sad_type + ' updated — added to ' + FORMAT(@sad_month, 'MMMM yyyy') + ' salary' AS message;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.deleteSalaryAddition @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.SalaryAdditions WHERE sad_id = @id AND dbo.fn_salaryReleased(sad_employee, sad_month) = 'Y')
    BEGIN SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message; RETURN; END
    DELETE FROM dbo.SalaryAdditions WHERE sad_id = @id;
    IF @@ROWCOUNT = 0 SELECT 0 AS id, 'Entry not found' AS message;
    ELSE SELECT @id AS id, 'Entry deleted' AS message;
END
GO

-- ─── Supervisor permission: Option "StaffSupervisor" under HR (Menu Allocation > Option) ───
-- Admins and roles with this option enter everyone's attendance, advances, staff purchases and release salaries.
-- Other users see only their own attendance and pay in the mobile app (create_staff_self_service.sql).
DECLARE @hrMenu INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');
IF @hrMenu IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_type = 'Option' AND m_link = 'StaffSupervisor')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Staff Supervisor', 'StaffSupervisor', 'fa-user-secret', @hrMenu, 'Option', 1, dbo.GetGulfTime());
DECLARE @opt INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_type = 'Option' AND m_link = 'StaffSupervisor');
IF @opt IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @opt)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @opt, 1, dbo.GetGulfTime());
GO

-- 'Y' when @username is an active admin or has the StaffSupervisor option.
CREATE OR ALTER FUNCTION dbo.fn_isStaffSupervisor (@username NVARCHAR(100))
RETURNS CHAR(1)
AS
BEGIN
    DECLARE @id INT, @admin CHAR(1);
    SELECT @id = u_id, @admin = ISNULL(u_is_admin, 'N') FROM dbo.Users
    WHERE u_username = @username AND ISNULL(u_active_yn, 'Y') = 'Y';
    IF @id IS NULL RETURN 'N';
    IF @admin = 'Y' RETURN 'Y';
    RETURN dbo.fn_hasOption(@id, 'StaffSupervisor');
END
GO

-- ─── Released salaries (payslips): a frozen copy of the salary sheet row ───
IF OBJECT_ID('dbo.SalaryReleases', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.SalaryReleases (
        sr_id            INT IDENTITY(1,1) PRIMARY KEY,
        sr_employee      INT NOT NULL CONSTRAINT FK_SalaryReleases_Employee REFERENCES dbo.Employees(e_id),
        sr_month         DATE NOT NULL,
        sr_pay_type      VARCHAR(10) NOT NULL,
        sr_rate          DECIMAL(18,2) NOT NULL,
        sr_days          INT NOT NULL,
        sr_hours         DECIMAL(10,2) NOT NULL,
        sr_gross         DECIMAL(18,2) NOT NULL,
        sr_advances      DECIMAL(18,2) NOT NULL,
        sr_purchases     DECIMAL(18,2) NOT NULL,
        sr_net           DECIMAL(18,2) NOT NULL,
        sr_paid_mode     VARCHAR(10) NOT NULL CONSTRAINT DF_SalaryReleases_Mode DEFAULT ('Cash')
                         CONSTRAINT CK_SalaryReleases_Mode CHECK (sr_paid_mode IN ('Cash', 'Bank')),
        sr_account       INT NULL CONSTRAINT FK_SalaryReleases_Account REFERENCES dbo.BankAccounts(ba_id),
        sr_paid_date     DATE NOT NULL,
        sr_remarks       NVARCHAR(500) NULL,
        sr_released_by   INT NOT NULL,
        sr_released_date DATETIME NOT NULL CONSTRAINT DF_SalaryReleases_Date DEFAULT (dbo.GetGulfTime()),
        CONSTRAINT UQ_SalaryReleases UNIQUE (sr_employee, sr_month)
    );
END
GO
-- incentives and bonus frozen on the payslip (older databases)
IF COL_LENGTH('dbo.SalaryReleases', 'sr_incentives') IS NULL
    ALTER TABLE dbo.SalaryReleases ADD sr_incentives DECIMAL(18,2) NOT NULL CONSTRAINT DF_SalaryReleases_Incentives DEFAULT (0);
IF COL_LENGTH('dbo.SalaryReleases', 'sr_bonus') IS NULL
    ALTER TABLE dbo.SalaryReleases ADD sr_bonus DECIMAL(18,2) NOT NULL CONSTRAINT DF_SalaryReleases_Bonus DEFAULT (0);
-- money book: pot the cash was paid from (NULL = cash box) and the notes handed over JSON [{t,d,c}]
IF COL_LENGTH('dbo.SalaryReleases', 'sr_pot') IS NULL ALTER TABLE dbo.SalaryReleases ADD sr_pot INT NULL;
IF COL_LENGTH('dbo.SalaryReleases', 'sr_denoms') IS NULL ALTER TABLE dbo.SalaryReleases ADD sr_denoms NVARCHAR(MAX) NULL;
-- incentive / bonus made by releaseSalary from money paid above the net (SalaryReleases.sr_id; removed with the release)
IF COL_LENGTH('dbo.SalaryAdditions', 'sad_release') IS NULL ALTER TABLE dbo.SalaryAdditions ADD sad_release INT NULL;
GO

-- 'Y' when the salary of @employee for the month of @date is released (its attendance / advances / purchases are locked).
CREATE OR ALTER FUNCTION dbo.fn_salaryReleased (@employee INT, @date DATE)
RETURNS CHAR(1)
AS
BEGIN
    IF @date IS NULL RETURN 'N';
    RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.SalaryReleases
                             WHERE sr_employee = @employee AND sr_month = DATEFROMPARTS(YEAR(@date), MONTH(@date), 1))
                THEN 'Y' ELSE 'N' END;
END
GO

-- ─── Salary of a month, live from attendance / advances / purchases (one row per staff member) ───
--   gross: Fixed = monthly salary, Daily = days present x rate, Hourly = hours x rate
--   net   = gross + incentives + bonus - advances - staff purchases (negative = staff owes the shop)
-- Staff listed: active and joined by month end, or anyone with attendance / advances / purchases / incentives in the month.
CREATE OR ALTER FUNCTION dbo.fn_salarySheet (@start DATE, @shop INT, @employee INT)
RETURNS TABLE
AS
RETURN
(
    WITH att AS (
        SELECT a_employee, COUNT(*) AS days, SUM(ISNULL(a_hours, 0)) AS hours,
               SUM(CASE WHEN a_end_time IS NULL THEN 1 ELSE 0 END) AS open_days
        FROM dbo.Attendance WHERE a_date BETWEEN @start AND EOMONTH(@start) GROUP BY a_employee
    ), adv AS (
        SELECT sa_employee, SUM(sa_amount) AS amount, COUNT(*) AS cnt
        FROM dbo.SalaryAdvances WHERE sa_month = @start GROUP BY sa_employee
    ), pur AS (
        SELECT stp_employee, SUM(stp_amount) AS amount, COUNT(*) AS cnt
        FROM dbo.StaffPurchases WHERE stp_month = @start GROUP BY stp_employee
    ), ad AS (
        SELECT sad_employee, SUM(CASE WHEN sad_type = 'Incentive' THEN sad_amount ELSE 0 END) AS incentives,
               SUM(CASE WHEN sad_type = 'Bonus' THEN sad_amount ELSE 0 END) AS bonus, COUNT(*) AS cnt
        FROM dbo.SalaryAdditions WHERE sad_month = @start GROUP BY sad_employee
    )
    SELECT e.e_id, e.e_code, e.e_name, e.e_shop, s.s_name, e.e_pay_type, CAST(ISNULL(e.e_salary, 0) AS DECIMAL(18,2)) AS rate,
           md.md_name AS designation,
           ISNULL(att.days, 0) AS days, CAST(ISNULL(att.hours, 0) AS DECIMAL(10,2)) AS hours, ISNULL(att.open_days, 0) AS open_days,
           CAST(CASE e.e_pay_type
                    WHEN 'Fixed'  THEN ISNULL(e.e_salary, 0)
                    WHEN 'Daily'  THEN ISNULL(att.days, 0) * ISNULL(e.e_salary, 0)
                    WHEN 'Hourly' THEN ISNULL(att.hours, 0) * ISNULL(e.e_salary, 0)
                    ELSE 0 END AS DECIMAL(18,2)) AS gross,
           CAST(ISNULL(adv.amount, 0) AS DECIMAL(18,2)) AS advances, ISNULL(adv.cnt, 0) AS advance_count,
           CAST(ISNULL(pur.amount, 0) AS DECIMAL(18,2)) AS purchases, ISNULL(pur.cnt, 0) AS purchase_count,
           CAST(ISNULL(ad.incentives, 0) AS DECIMAL(18,2)) AS incentives, CAST(ISNULL(ad.bonus, 0) AS DECIMAL(18,2)) AS bonus,
           ISNULL(ad.cnt, 0) AS addition_count
    FROM dbo.Employees e
    LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
    LEFT JOIN dbo.MasterData md ON md.md_id = e.e_designation
    LEFT JOIN att ON att.a_employee = e.e_id
    LEFT JOIN adv ON adv.sa_employee = e.e_id
    LEFT JOIN pur ON pur.stp_employee = e.e_id
    LEFT JOIN ad ON ad.sad_employee = e.e_id
    WHERE (@shop = 0 OR e.e_shop = @shop)
      AND (@employee = 0 OR e.e_id = @employee)
      AND ((e.e_active_yn = 'Y' AND (e.e_join_date IS NULL OR e.e_join_date <= EOMONTH(@start)))
           OR att.a_employee IS NOT NULL OR adv.sa_employee IS NOT NULL OR pur.stp_employee IS NOT NULL OR ad.sad_employee IS NOT NULL
           OR EXISTS (SELECT 1 FROM dbo.SalaryReleases r WHERE r.sr_employee = e.e_id AND r.sr_month = @start))
);
GO

-- ─── Monthly salary sheet (@month 'yyyy-MM', blank = current Gulf month). Released rows show the frozen payslip figures. ───
CREATE OR ALTER PROCEDURE dbo.getSalarySheet
    @month    VARCHAR(7) = '',
    @shop     INT = 0,
    @employee INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @start DATE = CASE WHEN ISNULL(@month, '') = ''
                               THEN DATEFROMPARTS(YEAR(dbo.GetGulfTime()), MONTH(dbo.GetGulfTime()), 1)
                               ELSE CAST(@month + '-01' AS DATE) END;
    SELECT x.e_id AS ss_employee, x.e_code AS ss_employee_code, x.e_name AS ss_employee_name, x.designation AS ss_designation,
           x.e_shop AS ss_shop, x.s_name AS ss_shop_name, ISNULL(r.sr_pay_type, x.e_pay_type) AS ss_pay_type,
           ISNULL(r.sr_rate, x.rate) AS ss_rate, FORMAT(@start, 'yyyy-MM') AS ss_month,
           ISNULL(r.sr_days, x.days) AS ss_days, ISNULL(r.sr_hours, x.hours) AS ss_hours, x.open_days AS ss_open_days,
           ISNULL(r.sr_gross, x.gross) AS ss_gross, ISNULL(r.sr_advances, x.advances) AS ss_advances, x.advance_count AS ss_advance_count,
           ISNULL(r.sr_purchases, x.purchases) AS ss_purchases, x.purchase_count AS ss_purchase_count,
           ISNULL(r.sr_incentives, x.incentives) AS ss_incentives, ISNULL(r.sr_bonus, x.bonus) AS ss_bonus, x.addition_count AS ss_addition_count,
           ISNULL(r.sr_net, CAST(x.gross + x.incentives + x.bonus - x.advances - x.purchases AS DECIMAL(18,2))) AS ss_net,
           r.sr_id AS ss_release_id, CONVERT(CHAR(10), r.sr_paid_date, 120) AS ss_paid_date, r.sr_paid_mode AS ss_paid_mode,
           CASE WHEN r.sr_id IS NULL THEN NULL WHEN r.sr_paid_mode = 'Bank' THEN ba.ba_name ELSE mp.mp_name END AS ss_paid_from, r.sr_denoms AS ss_paid_denoms
    FROM dbo.fn_salarySheet(@start, @shop, @employee) x
    LEFT JOIN dbo.SalaryReleases r ON r.sr_employee = x.e_id AND r.sr_month = @start
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = r.sr_account
    LEFT JOIN dbo.MoneyPots mp ON mp.mp_id = r.sr_pot
    ORDER BY x.e_name;
END
GO

-- ─── Release a month's salary: freezes the figures as a payslip and locks the month for that staff member ───
-- Cash: @pot = money book pot it is paid from (NULL = cash box of the staff member's shop), @denoms = notes handed over
--   [{t:'N'|'C',d,c}] (cash pots only, must add up to @amount).
-- @amount = money actually paid (NULL = the net). More than the net: the extra is added as an Incentive or Bonus (@extra_type) of that month
--   (SalaryAdditions.sad_release, removed again by unreleaseSalary), so net = amount paid. Less than the net is refused.
-- @net = the net the user saw; refused when the salary has changed since, so a change never turns into an incentive / bonus.
CREATE OR ALTER PROCEDURE dbo.releaseSalary
    @employee   INT,
    @month      VARCHAR(7),
    @paid_mode  VARCHAR(10) = 'Cash',
    @account    INT = NULL,
    @paid_date  DATE = NULL,
    @remarks    NVARCHAR(500) = '',
    @user       INT,
    @pot        INT = NULL,
    @denoms     NVARCHAR(MAX) = NULL,
    @amount     DECIMAL(18,2) = NULL,
    @net        DECIMAL(18,2) = NULL,
    @extra_type VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @start DATE = TRY_CAST(ISNULL(@month, '') + '-01' AS DATE);
    SET @paid_mode = ISNULL(NULLIF(@paid_mode, ''), 'Cash');
    SET @account = CASE WHEN @paid_mode = 'Bank' THEN NULLIF(@account, 0) ELSE NULL END;
    SET @pot = CASE WHEN @paid_mode = 'Cash' THEN NULLIF(@pot, 0) ELSE NULL END;
    SET @paid_date = ISNULL(@paid_date, CAST(dbo.GetGulfTime() AS DATE));

    IF @start IS NULL BEGIN SELECT 0 AS id, 'Invalid month' AS message; RETURN; END
    IF @start > CAST(dbo.GetGulfTime() AS DATE) BEGIN SELECT 0 AS id, 'This month has not started yet' AS message; RETURN; END
    IF @paid_mode NOT IN ('Cash', 'Bank') BEGIN SELECT 0 AS id, 'Paid by must be Cash or Bank' AS message; RETURN; END
    IF @paid_mode = 'Bank' AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @account)
    BEGIN SELECT 0 AS id, 'Please select the bank account' AS message; RETURN; END
    IF EXISTS (SELECT 1 FROM dbo.SalaryReleases WHERE sr_employee = @employee AND sr_month = @start)
    BEGIN SELECT 0 AS id, 'This salary is already released' AS message; RETURN; END
    IF EXISTS (SELECT 1 FROM dbo.Attendance WHERE a_employee = @employee AND a_end_time IS NULL
               AND a_date BETWEEN @start AND EOMONTH(@start))
    BEGIN SELECT 0 AS id, 'Some attendance days of this month have no end time — fix them first' AS message; RETURN; END

    DECLARE @now_net DECIMAL(18,2), @shop INT, @extra DECIMAL(18,2), @potType VARCHAR(10);
    SELECT @now_net = CAST(x.gross + x.incentives + x.bonus - x.advances - x.purchases AS DECIMAL(18,2)), @shop = x.e_shop
    FROM dbo.fn_salarySheet(@start, 0, @employee) x;
    IF @now_net IS NULL BEGIN SELECT 0 AS id, 'Staff member not found for this month' AS message; RETURN; END
    IF @net IS NOT NULL AND @net <> @now_net
    BEGIN SELECT 0 AS id, CONCAT('The salary has changed: the net is now ', @now_net, '. Refresh and check it again') AS message; RETURN; END

    -- pot the cash comes from: one of the shop's own pots (any shop's when the staff member has no shop)
    IF @pot IS NOT NULL
    BEGIN
        SELECT @potType = mp_type FROM dbo.MoneyPots WHERE mp_id = @pot AND mp_type <> 'Bank' AND (@shop IS NULL OR mp_shop = @shop);
        IF @potType IS NULL BEGIN SELECT 0 AS id, 'Please choose a money book pot of the staff member''s shop' AS message; RETURN; END
    END

    SET @amount = ISNULL(@amount, CASE WHEN @now_net > 0 THEN @now_net ELSE 0 END);
    IF @amount < 0 BEGIN SELECT 0 AS id, 'The amount paid cannot be negative' AS message; RETURN; END
    IF @now_net < 0 AND @amount > 0
    BEGIN SELECT 0 AS id, 'The staff member owes the shop this month, so there is nothing to pay' AS message; RETURN; END
    IF @amount < @now_net
    BEGIN SELECT 0 AS id, CONCAT('The amount paid (', @amount, ') is less than the net salary (', @now_net, ')') AS message; RETURN; END
    SET @extra = CASE WHEN @now_net >= 0 THEN @amount - @now_net ELSE 0 END;
    IF @extra > 0 AND ISNULL(@extra_type, '') NOT IN ('Incentive', 'Bonus')
    BEGIN SELECT 0 AS id, CONCAT('Choose Incentive or Bonus for the extra ', @extra) AS message; RETURN; END

    -- notes handed over: whole positive counts, one row per note; the total must be the amount paid
    SET @denoms = CASE WHEN ISJSON(@denoms) = 1 THEN
        (SELECT j.t, j.d, SUM(j.c) AS c FROM OPENJSON(@denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
         WHERE j.c > 0 AND j.d > 0 AND j.t IN ('N', 'C') GROUP BY j.t, j.d FOR JSON PATH) END;
    IF @denoms IS NOT NULL
    BEGIN
        IF ISNULL(@potType, '') NOT IN ('Cash', 'Change', 'Petty', 'Savings')
        BEGIN SELECT 0 AS id, 'Notes can be counted only for a cash pot' AS message; RETURN; END
        DECLARE @notes DECIMAL(18,2) = (SELECT SUM(j.d * j.c) FROM OPENJSON(@denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j);
        IF @notes <> @amount
        BEGIN SELECT 0 AS id, CONCAT('The notes (', @notes, ') must add up to the amount paid (', @amount, ')') AS message; RETURN; END
    END
    ELSE IF @amount > 0 AND @potType IN ('Cash', 'Change', 'Petty', 'Savings')
    BEGIN SELECT 0 AS id, 'Please enter the notes paid' AS message; RETURN; END

    DECLARE @id INT, @add INT;
    BEGIN TRANSACTION;
    IF @extra > 0
    BEGIN
        INSERT INTO dbo.SalaryAdditions (sad_employee, sad_type, sad_date, sad_month, sad_amount, sad_remarks, sad_cre_by)
        VALUES (@employee, @extra_type, @paid_date, @start, @extra, N'Extra paid with the salary', @user);
        SET @add = CAST(SCOPE_IDENTITY() AS INT);
    END
    INSERT INTO dbo.SalaryReleases (sr_employee, sr_month, sr_pay_type, sr_rate, sr_days, sr_hours, sr_gross, sr_advances,
                                    sr_purchases, sr_incentives, sr_bonus, sr_net, sr_paid_mode, sr_account, sr_paid_date, sr_remarks, sr_released_by,
                                    sr_pot, sr_denoms)
    SELECT x.e_id, @start, x.e_pay_type, x.rate, x.days, x.hours, x.gross, x.advances, x.purchases, x.incentives, x.bonus,
           CAST(x.gross + x.incentives + x.bonus - x.advances - x.purchases AS DECIMAL(18,2)), @paid_mode, @account, @paid_date, NULLIF(@remarks, ''), @user,
           @pot, @denoms
    FROM dbo.fn_salarySheet(@start, 0, @employee) x;
    SET @id = CAST(SCOPE_IDENTITY() AS INT);
    IF @add IS NOT NULL UPDATE dbo.SalaryAdditions SET sad_release = @id WHERE sad_id = @add;
    COMMIT TRANSACTION;

    SELECT @id AS id, CONCAT('Salary released', CASE WHEN @extra > 0 THEN CONCAT(' — extra ', @extra, ' added as ', LOWER(@extra_type)) END) AS message;
END
GO

-- Undo a release (unlocks the month). The incentive / bonus made from extra money paid with it goes too.
CREATE OR ALTER PROCEDURE dbo.unreleaseSalary @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    DELETE FROM dbo.SalaryReleases WHERE sr_id = @id;
    DECLARE @n INT = @@ROWCOUNT;
    IF @n > 0 DELETE FROM dbo.SalaryAdditions WHERE sad_release = @id;
    COMMIT TRANSACTION;
    IF @n = 0 SELECT 0 AS id, 'Release not found' AS message;
    ELSE SELECT @id AS id, 'Release undone — the month can be edited again' AS message;
END
GO

-- ─── Payslip: 1 header, 2 advances, 3 staff purchases, 4 incentives & bonus. Supervisors see any; others only their own (@username). ───
CREATE OR ALTER PROCEDURE dbo.getSalarySlip
    @id       INT,
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @emp INT, @month DATE;
    SELECT @emp = r.sr_employee, @month = r.sr_month
    FROM dbo.SalaryReleases r
    WHERE r.sr_id = @id
      AND (dbo.fn_isStaffSupervisor(@username) = 'Y'
           OR EXISTS (SELECT 1 FROM dbo.Employees e JOIN dbo.Users u ON u.u_id = e.e_user
                      WHERE e.e_id = r.sr_employee AND u.u_username = @username));

    SELECT r.sr_id, CONVERT(CHAR(7), r.sr_month, 120) AS sr_month, FORMAT(r.sr_month, 'MMMM yyyy') AS sr_month_name,
           e.e_code, e.e_name, md.md_name AS designation, s.s_name AS shop,
           r.sr_pay_type, r.sr_rate, r.sr_days, r.sr_hours, r.sr_gross, r.sr_advances, r.sr_purchases, r.sr_incentives, r.sr_bonus, r.sr_net,
           r.sr_paid_mode, ba.ba_name AS sr_account_name, CONVERT(CHAR(10), r.sr_paid_date, 120) AS sr_paid_date,
           r.sr_remarks, u.u_name AS sr_released_by, CONVERT(CHAR(16), r.sr_released_date, 120) AS sr_released_date
    FROM dbo.SalaryReleases r
    JOIN dbo.Employees e ON e.e_id = r.sr_employee
    LEFT JOIN dbo.MasterData md ON md.md_id = e.e_designation
    LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = r.sr_account
    LEFT JOIN dbo.Users u ON u.u_id = r.sr_released_by
    WHERE r.sr_id = @id AND @emp IS NOT NULL;

    SELECT CONVERT(CHAR(10), sa_date, 120) AS date, sa_amount AS amount, sa_payment_mode AS mode, sa_remarks AS remarks
    FROM dbo.SalaryAdvances WHERE sa_employee = @emp AND sa_month = @month ORDER BY sa_date;

    SELECT CONVERT(CHAR(10), stp_date, 120) AS date, stp_bill_no AS bill_no, stp_bill_id AS bill_id, stp_amount AS amount, stp_remarks AS remarks
    FROM dbo.StaffPurchases WHERE stp_employee = @emp AND stp_month = @month ORDER BY stp_date;

    SELECT CONVERT(CHAR(10), sad_date, 120) AS date, sad_type AS type, sad_amount AS amount, sad_remarks AS remarks
    FROM dbo.SalaryAdditions WHERE sad_employee = @emp AND sad_month = @month ORDER BY sad_date;
END
GO

-- ─── Menus: HR > Salary Sheet, Salary Advances, Staff Purchases, Incentives & Bonus (granted to Admin role 1) ───
DECLARE @hr INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');
DECLARE @menus TABLE (name NVARCHAR(100), link NVARCHAR(100), icon NVARCHAR(50));
INSERT INTO @menus VALUES ('Salary Sheet', 'salary-sheet', 'fa-calculator'),
                          ('Salary Advances', 'salary-advances', 'fa-hand-o-right'),
                          ('Staff Purchases', 'staff-purchases', 'fa-shopping-bag'),
                          ('Incentives & Bonus', 'salary-additions', 'fa-gift');
IF @hr IS NOT NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    SELECT m.name, m.link, m.icon, @hr, 'MenuItem', 1, dbo.GetGulfTime()
    FROM @menus m WHERE NOT EXISTS (SELECT 1 FROM dbo.Menus x WHERE x.m_link = m.link);

    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
    SELECT 1, x.m_id, 1, dbo.GetGulfTime()
    FROM dbo.Menus x JOIN @menus m ON m.link = x.m_link
    WHERE NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = x.m_id);
END
SELECT m_id, m_name, m_link FROM dbo.Menus WHERE m_link IN ('salary-sheet', 'salary-advances', 'staff-purchases', 'salary-additions');
GO
