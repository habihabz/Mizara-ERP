-- =============================================================
-- Staff salary: salary advances, staff purchases (till bills) and the monthly salary sheet
--   * Pay types: Fixed (e_salary = month), Daily (e_salary = per day present), Hourly (e_salary = per hour).
--   * SalaryAdvances  (sa_)  money given to staff before pay day, deducted from that month's salary.
--   * StaffPurchases  (stp_) goods staff bought in the shop on credit; stp_bill_no / stp_bill_id point at the
--     Qbizo till bill (SalesHeader.VoucherNumber / TransactionID) so the bill can be opened. One bill is
--     deducted once only.
--   * *_month = first day of the salary month the amount is deducted from (default: month of the date).
--   * getSalarySheet: gross (Fixed salary / days x rate / hours x rate) - advances - purchases = net.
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
           sa.sa_remarks, sa.sa_cre_by, u.u_name AS sa_cre_by_name, sa.sa_cre_date
    FROM dbo.SalaryAdvances sa
    INNER JOIN dbo.Employees e ON e.e_id = sa.sa_employee
    LEFT  JOIN dbo.BankAccounts ba ON ba.ba_id = sa.sa_account
    LEFT  JOIN dbo.Users u ON u.u_id = sa.sa_cre_by
    WHERE (@employee = 0 OR sa.sa_employee = @employee)
      AND (@shop = 0 OR e.e_shop = @shop)
      AND (@m IS NULL OR sa.sa_month = @m)
    ORDER BY sa.sa_date DESC, sa.sa_id DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateSalaryAdvance
    @sa_id            INT,
    @sa_employee      INT,
    @sa_date          DATE,
    @sa_month         DATE = NULL,
    @sa_amount        DECIMAL(18,2),
    @sa_payment_mode  VARCHAR(10) = 'Cash',
    @sa_account       INT = NULL,
    @sa_remarks       NVARCHAR(500) = '',
    @user             INT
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

    IF ISNULL(@sa_id, 0) = 0
    BEGIN
        INSERT INTO dbo.SalaryAdvances (sa_employee, sa_date, sa_month, sa_amount, sa_payment_mode, sa_account, sa_remarks, sa_cre_by)
        VALUES (@sa_employee, @sa_date, @sa_month, @sa_amount, @sa_payment_mode, @sa_account, NULLIF(@sa_remarks, ''), @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Advance saved' AS message;
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.SalaryAdvances WHERE sa_id = @sa_id)
        BEGIN SELECT 0 AS id, 'Advance not found' AS message; RETURN; END
        UPDATE dbo.SalaryAdvances
        SET sa_employee = @sa_employee, sa_date = @sa_date, sa_month = @sa_month, sa_amount = @sa_amount,
            sa_payment_mode = @sa_payment_mode, sa_account = @sa_account, sa_remarks = NULLIF(@sa_remarks, ''),
            sa_upd_by = @user, sa_upd_date = dbo.GetGulfTime()
        WHERE sa_id = @sa_id;
        SELECT @sa_id AS id, 'Advance updated' AS message;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.deleteSalaryAdvance @id INT
AS
BEGIN
    SET NOCOUNT ON;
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
    IF @stp_bill_no IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.StaffPurchases WHERE stp_bill_no = @stp_bill_no AND stp_id <> ISNULL(@stp_id, 0))
    BEGIN
        SELECT 0 AS id, 'Bill ' + @stp_bill_no + ' is already entered for '
               + (SELECT TOP 1 e.e_name FROM dbo.StaffPurchases s JOIN dbo.Employees e ON e.e_id = s.stp_employee WHERE s.stp_bill_no = @stp_bill_no) AS message;
        RETURN;
    END

    IF ISNULL(@stp_id, 0) = 0
    BEGIN
        INSERT INTO dbo.StaffPurchases (stp_employee, stp_date, stp_month, stp_bill_no, stp_bill_id, stp_amount, stp_remarks, stp_cre_by)
        VALUES (@stp_employee, @stp_date, @stp_month, @stp_bill_no, @stp_bill_id, @stp_amount, NULLIF(@stp_remarks, ''), @user);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Staff purchase saved' AS message;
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
        SELECT @stp_id AS id, 'Staff purchase updated' AS message;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.deleteStaffPurchase @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM dbo.StaffPurchases WHERE stp_id = @id;
    IF @@ROWCOUNT = 0 SELECT 0 AS id, 'Staff purchase not found' AS message;
    ELSE SELECT @id AS id, 'Staff purchase deleted' AS message;
END
GO

-- ─── Monthly salary sheet ────────────────────────────────────
-- One row per staff member for @month ('yyyy-MM', blank = current Gulf month): active staff who had joined by
-- month end, plus anyone with attendance / advances / purchases in the month.
--   gross: Fixed = monthly salary, Daily = days present x rate, Hourly = hours x rate
--   net   = gross - advances - staff purchases (negative = staff owes the shop)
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
    DECLARE @end DATE = EOMONTH(@start);

    ;WITH att AS (
        SELECT a_employee, COUNT(*) AS days, SUM(ISNULL(a_hours, 0)) AS hours,
               SUM(CASE WHEN a_end_time IS NULL THEN 1 ELSE 0 END) AS open_days
        FROM dbo.Attendance WHERE a_date BETWEEN @start AND @end GROUP BY a_employee
    ), adv AS (
        SELECT sa_employee, SUM(sa_amount) AS amount, COUNT(*) AS cnt
        FROM dbo.SalaryAdvances WHERE sa_month = @start GROUP BY sa_employee
    ), pur AS (
        SELECT stp_employee, SUM(stp_amount) AS amount, COUNT(*) AS cnt
        FROM dbo.StaffPurchases WHERE stp_month = @start GROUP BY stp_employee
    ), x AS (
        SELECT e.e_id, e.e_code, e.e_name, e.e_shop, s.s_name, e.e_pay_type, ISNULL(e.e_salary, 0) AS rate,
               md.md_name AS designation,
               ISNULL(att.days, 0) AS days, CAST(ISNULL(att.hours, 0) AS DECIMAL(10,2)) AS hours, ISNULL(att.open_days, 0) AS open_days,
               CAST(CASE e.e_pay_type
                        WHEN 'Fixed'  THEN ISNULL(e.e_salary, 0)
                        WHEN 'Daily'  THEN ISNULL(att.days, 0) * ISNULL(e.e_salary, 0)
                        WHEN 'Hourly' THEN ISNULL(att.hours, 0) * ISNULL(e.e_salary, 0)
                        ELSE 0 END AS DECIMAL(18,2)) AS gross,
               CAST(ISNULL(adv.amount, 0) AS DECIMAL(18,2)) AS advances, ISNULL(adv.cnt, 0) AS advance_count,
               CAST(ISNULL(pur.amount, 0) AS DECIMAL(18,2)) AS purchases, ISNULL(pur.cnt, 0) AS purchase_count
        FROM dbo.Employees e
        LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
        LEFT JOIN dbo.MasterData md ON md.md_id = e.e_designation
        LEFT JOIN att ON att.a_employee = e.e_id
        LEFT JOIN adv ON adv.sa_employee = e.e_id
        LEFT JOIN pur ON pur.stp_employee = e.e_id
        WHERE (@shop = 0 OR e.e_shop = @shop)
          AND (@employee = 0 OR e.e_id = @employee)
          AND ((e.e_active_yn = 'Y' AND (e.e_join_date IS NULL OR e.e_join_date <= @end))
               OR att.a_employee IS NOT NULL OR adv.sa_employee IS NOT NULL OR pur.stp_employee IS NOT NULL)
    )
    SELECT x.e_id AS ss_employee, x.e_code AS ss_employee_code, x.e_name AS ss_employee_name, x.designation AS ss_designation,
           x.e_shop AS ss_shop, x.s_name AS ss_shop_name, x.e_pay_type AS ss_pay_type, x.rate AS ss_rate,
           FORMAT(@start, 'yyyy-MM') AS ss_month, x.days AS ss_days, x.hours AS ss_hours, x.open_days AS ss_open_days,
           x.gross AS ss_gross, x.advances AS ss_advances, x.advance_count AS ss_advance_count,
           x.purchases AS ss_purchases, x.purchase_count AS ss_purchase_count,
           CAST(x.gross - x.advances - x.purchases AS DECIMAL(18,2)) AS ss_net
    FROM x
    ORDER BY x.e_name;
END
GO

-- ─── Menus: HR > Salary Sheet, Salary Advances, Staff Purchases (granted to Admin role 1) ───
DECLARE @hr INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');
DECLARE @menus TABLE (name NVARCHAR(100), link NVARCHAR(100), icon NVARCHAR(50));
INSERT INTO @menus VALUES ('Salary Sheet', 'salary-sheet', 'fa-calculator'),
                          ('Salary Advances', 'salary-advances', 'fa-hand-o-right'),
                          ('Staff Purchases', 'staff-purchases', 'fa-shopping-bag');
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
SELECT m_id, m_name, m_link FROM dbo.Menus WHERE m_link IN ('salary-sheet', 'salary-advances', 'staff-purchases');
GO
