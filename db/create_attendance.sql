-- =============================================================
-- Attendance / Timesheet — track employee check-in & check-out
-- Re-runnable: IF NOT EXISTS guards on table, columns and SPs.
-- =============================================================
SET QUOTED_IDENTIFIER ON;
GO

-- ─── Table ───────────────────────────────────────────────────
IF NOT EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_NAME = 'Attendance')
BEGIN
    CREATE TABLE dbo.Attendance (
        a_id            INT IDENTITY(1,1) PRIMARY KEY,
        a_employee      INT NOT NULL CONSTRAINT FK_Attendance_Employee REFERENCES dbo.Employees(e_id),
        a_date          DATE NOT NULL,
        a_start_time    TIME NOT NULL,
        a_end_time      TIME NULL,
        a_hours         AS (CASE WHEN a_end_time IS NOT NULL AND a_end_time > a_start_time
                                 THEN CAST(DATEDIFF(MINUTE, a_start_time, a_end_time) / 60.0 AS DECIMAL(6,2))
                                 ELSE NULL END) PERSISTED,
        a_remarks       NVARCHAR(500) NULL,
        a_cre_by        INT NOT NULL,
        a_cre_date      DATETIME NOT NULL CONSTRAINT DF_Attendance_CreDate DEFAULT (dbo.GetGulfTime()),
        CONSTRAINT UQ_Attendance_Employee_Date UNIQUE (a_employee, a_date)
    );
END
GO

-- ─── Self check-in columns (staff starting their own day from the app; see create_staff_self_service.sql) ───
IF COL_LENGTH('dbo.Attendance', 'a_self_yn') IS NULL
    ALTER TABLE dbo.Attendance ADD a_self_yn CHAR(1) NOT NULL CONSTRAINT DF_Attendance_SelfYn DEFAULT ('N');
IF COL_LENGTH('dbo.Attendance', 'a_start_method') IS NULL
    ALTER TABLE dbo.Attendance ADD a_start_method VARCHAR(12) NULL;   -- Supervisor / GPS / Wi-Fi
IF COL_LENGTH('dbo.Attendance', 'a_start_lat') IS NULL
    ALTER TABLE dbo.Attendance ADD a_start_lat DECIMAL(9,6) NULL, a_start_lng DECIMAL(9,6) NULL,
                                   a_start_distance_m INT NULL, a_start_ip VARCHAR(45) NULL;
IF COL_LENGTH('dbo.Attendance', 'a_end_method') IS NULL
    ALTER TABLE dbo.Attendance ADD a_end_method VARCHAR(12) NULL, a_end_lat DECIMAL(9,6) NULL, a_end_lng DECIMAL(9,6) NULL;
-- Shop worked at (staff may work at another shop than their home shop Employees.e_shop; NULL = home shop)
IF COL_LENGTH('dbo.Attendance', 'a_shop') IS NULL
    ALTER TABLE dbo.Attendance ADD a_shop INT NULL CONSTRAINT FK_Attendance_Shop REFERENCES dbo.Shops(s_id);
-- Corrections: the times first entered (kept once, on the first change) and who changed them last
IF COL_LENGTH('dbo.Attendance', 'a_corrected_yn') IS NULL
    ALTER TABLE dbo.Attendance ADD a_corrected_yn CHAR(1) NOT NULL CONSTRAINT DF_Attendance_CorrectedYn DEFAULT ('N'),
                                   a_orig_start TIME NULL, a_orig_end TIME NULL, a_upd_by INT NULL, a_upd_date DATETIME NULL;
GO

-- ─── getAttendances — list with employee name, code, shop ───
IF OBJECT_ID('dbo.getAttendances', 'P') IS NOT NULL DROP PROCEDURE dbo.getAttendances;
GO
CREATE PROCEDURE dbo.getAttendances
    @employee INT = 0,
    @from_date DATE = NULL,
    @to_date DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.a_id, a.a_employee, a.a_date,
           CONVERT(VARCHAR(5), a.a_start_time, 108) AS a_start_time,
           CASE WHEN a.a_end_time IS NOT NULL THEN CONVERT(VARCHAR(5), a.a_end_time, 108) ELSE NULL END AS a_end_time,
           a.a_hours, a.a_remarks, a.a_cre_by, a.a_cre_date,
           e.e_code     AS a_employee_code,
           e.e_name     AS a_employee_name,
           ISNULL(a.a_shop, e.e_shop) AS a_shop,
           s.s_name     AS a_shop_name,
           e.e_pay_type AS a_pay_type,
           e.e_salary   AS a_salary,
           u.u_name     AS a_cre_by_name,
           a.a_self_yn, ISNULL(a.a_start_method, 'Supervisor') AS a_start_method, a.a_start_distance_m, a.a_end_method,
           a.a_corrected_yn, CONVERT(VARCHAR(5), a.a_orig_start, 108) AS a_orig_start, CONVERT(VARCHAR(5), a.a_orig_end, 108) AS a_orig_end,
           (SELECT uu.u_name FROM dbo.Users uu WHERE uu.u_id = a.a_upd_by) AS a_upd_by_name, a.a_upd_date
    FROM dbo.Attendance a
    INNER JOIN dbo.Employees e ON e.e_id = a.a_employee
    LEFT  JOIN dbo.Shops     s ON s.s_id = ISNULL(a.a_shop, e.e_shop)
    LEFT  JOIN dbo.Users     u ON u.u_id = a.a_cre_by
    WHERE (@employee = 0 OR a.a_employee = @employee)
      AND (@from_date IS NULL OR a.a_date >= @from_date)
      AND (@to_date   IS NULL OR a.a_date <= @to_date)
    ORDER BY a.a_date DESC, e.e_name;
END
GO

-- ─── getAttendance — single record by id ────────────────────
IF OBJECT_ID('dbo.getAttendance', 'P') IS NOT NULL DROP PROCEDURE dbo.getAttendance;
GO
CREATE PROCEDURE dbo.getAttendance
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.a_id, a.a_employee, a.a_date,
           CONVERT(VARCHAR(5), a.a_start_time, 108) AS a_start_time,
           CASE WHEN a.a_end_time IS NOT NULL THEN CONVERT(VARCHAR(5), a.a_end_time, 108) ELSE NULL END AS a_end_time,
           a.a_hours, a.a_remarks, a.a_cre_by, a.a_cre_date,
           e.e_code     AS a_employee_code,
           e.e_name     AS a_employee_name,
           ISNULL(a.a_shop, e.e_shop) AS a_shop,
           s.s_name     AS a_shop_name,
           e.e_pay_type AS a_pay_type,
           e.e_salary   AS a_salary,
           u.u_name     AS a_cre_by_name,
           a.a_self_yn, ISNULL(a.a_start_method, 'Supervisor') AS a_start_method, a.a_start_distance_m, a.a_end_method,
           a.a_corrected_yn, CONVERT(VARCHAR(5), a.a_orig_start, 108) AS a_orig_start, CONVERT(VARCHAR(5), a.a_orig_end, 108) AS a_orig_end,
           (SELECT uu.u_name FROM dbo.Users uu WHERE uu.u_id = a.a_upd_by) AS a_upd_by_name, a.a_upd_date
    FROM dbo.Attendance a
    INNER JOIN dbo.Employees e ON e.e_id = a.a_employee
    LEFT  JOIN dbo.Shops     s ON s.s_id = ISNULL(a.a_shop, e.e_shop)
    LEFT  JOIN dbo.Users     u ON u.u_id = a.a_cre_by
    WHERE a.a_id = @id;
END
GO

-- ─── createOrUpdateAttendance ───────────────────────────────
IF OBJECT_ID('dbo.createOrUpdateAttendance', 'P') IS NOT NULL DROP PROCEDURE dbo.createOrUpdateAttendance;
GO
CREATE PROCEDURE dbo.createOrUpdateAttendance
    @a_id           INT,
    @a_employee     INT,
    @a_date         DATE,
    @a_start_time   TIME,
    @a_end_time     TIME = NULL,
    @a_remarks      NVARCHAR(500) = '',
    @a_cre_by       INT,
    @a_shop         INT = 0          -- shop worked at; 0 = keep / the staff member's home shop
AS
BEGIN
    SET NOCOUNT ON;

    -- Validate employee
    IF @a_employee = 0 OR NOT EXISTS (SELECT 1 FROM dbo.Employees WHERE e_id = @a_employee)
    BEGIN
        SELECT 0 AS id, 'Please select an employee' AS message;
        RETURN;
    END

    -- Validate date
    IF @a_date IS NULL
    BEGIN
        SELECT 0 AS id, 'Please enter the date' AS message;
        RETURN;
    END

    -- End time must be after start time
    IF @a_end_time IS NOT NULL AND @a_end_time <= @a_start_time
    BEGIN
        SELECT 0 AS id, 'End time must be after start time' AS message;
        RETURN;
    END

    -- Month locked once the salary is released (SalaryReleases, create_staff_salary.sql)
    -- (dynamic SQL so this script also runs before SalaryReleases exists on a new database)
    DECLARE @locked BIT = 0;
    IF OBJECT_ID('dbo.SalaryReleases', 'U') IS NOT NULL
        EXEC sp_executesql N'SELECT @locked = 1 WHERE EXISTS (
            SELECT 1 FROM dbo.SalaryReleases r
            WHERE (r.sr_employee = @emp AND r.sr_month = DATEFROMPARTS(YEAR(@date), MONTH(@date), 1))
               OR EXISTS (SELECT 1 FROM dbo.Attendance a WHERE a.a_id = @id AND a.a_employee = r.sr_employee
                          AND r.sr_month = DATEFROMPARTS(YEAR(a.a_date), MONTH(a.a_date), 1)))',
            N'@emp INT, @date DATE, @id INT, @locked BIT OUTPUT', @a_employee, @a_date, @a_id, @locked OUTPUT;
    IF @locked = 1
    BEGIN
        SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message;
        RETURN;
    END

    -- Duplicate check: same employee + same date (excluding current record on update)
    IF EXISTS (
        SELECT 1 FROM dbo.Attendance
        WHERE a_employee = @a_employee AND a_date = @a_date AND a_id <> @a_id
    )
    BEGIN
        SELECT 0 AS id, 'Attendance for this employee on this date already exists' AS message;
        RETURN;
    END

    IF @a_id = 0
    BEGIN
        INSERT INTO dbo.Attendance (a_employee, a_date, a_start_time, a_end_time, a_remarks, a_cre_by, a_start_method, a_shop)
        VALUES (@a_employee, @a_date, @a_start_time, @a_end_time, @a_remarks, @a_cre_by, 'Supervisor',
                ISNULL(NULLIF(@a_shop, 0), (SELECT e_shop FROM dbo.Employees WHERE e_id = @a_employee)));
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        UPDATE dbo.Attendance
        SET a_employee   = @a_employee,
            a_date       = @a_date,
            a_start_time = @a_start_time,
            a_end_time   = @a_end_time,
            a_remarks    = @a_remarks,
            a_shop       = CASE WHEN ISNULL(@a_shop, 0) = 0 THEN a_shop ELSE @a_shop END,
            -- a time changed: keep the first-entered times once (check-in method stays as recorded)
            a_orig_start   = CASE WHEN a_corrected_yn = 'Y' THEN a_orig_start
                                  WHEN a_start_time <> @a_start_time OR ISNULL(a_end_time, '00:00') <> ISNULL(@a_end_time, '00:00') THEN a_start_time END,
            a_orig_end     = CASE WHEN a_corrected_yn = 'Y' THEN a_orig_end
                                  WHEN a_start_time <> @a_start_time OR ISNULL(a_end_time, '00:00') <> ISNULL(@a_end_time, '00:00') THEN a_end_time END,
            a_corrected_yn = CASE WHEN a_corrected_yn = 'Y' OR a_start_time <> @a_start_time
                                       OR ISNULL(a_end_time, '00:00') <> ISNULL(@a_end_time, '00:00') THEN 'Y' ELSE 'N' END,
            a_upd_by       = @a_cre_by,
            a_upd_date     = dbo.GetGulfTime()
        WHERE a_id = @a_id;
        SELECT @a_id AS id, 'Success' AS message;
    END
END
GO

-- ─── deleteAttendance ───────────────────────────────────────
IF OBJECT_ID('dbo.deleteAttendance', 'P') IS NOT NULL DROP PROCEDURE dbo.deleteAttendance;
GO
CREATE PROCEDURE dbo.deleteAttendance
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @locked BIT = 0;
    IF OBJECT_ID('dbo.SalaryReleases', 'U') IS NOT NULL
        EXEC sp_executesql N'SELECT @locked = 1 WHERE EXISTS (
            SELECT 1 FROM dbo.Attendance a JOIN dbo.SalaryReleases r ON r.sr_employee = a.a_employee
                AND r.sr_month = DATEFROMPARTS(YEAR(a.a_date), MONTH(a.a_date), 1)
            WHERE a.a_id = @id)', N'@id INT, @locked BIT OUTPUT', @id, @locked OUTPUT;
    IF @locked = 1
    BEGIN
        SELECT 0 AS id, 'The salary of that month is already released — undo the release first' AS message;
        RETURN;
    END
    DELETE FROM dbo.Attendance WHERE a_id = @id;
    SELECT @id AS id, 'Success' AS message;
END
GO

-- ─── Menu registration ──────────────────────────────────────
-- Attendance under HR (parent 143), menu id 145
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_id = 145)
BEGIN
    SET IDENTITY_INSERT dbo.Menus ON;
    INSERT INTO dbo.Menus (m_id, m_name, m_type, m_link, m_fa_icon, m_parrent, m_cre_by)
    VALUES (145, 'Attendance', 'MenuItem', 'attendance', 'fa-clock-o', 143, 1);
    SET IDENTITY_INSERT dbo.Menus OFF;
END

-- Grant to Admin role (1)
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = 145)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu) VALUES (1, 145);
GO

-- ─── Tests (transaction-safe) ───────────────────────────────
BEGIN TRAN;
    -- Need an employee first
    DECLARE @empId INT;
    SELECT TOP 1 @empId = e_id FROM dbo.Employees;

    IF @empId IS NULL
    BEGIN
        INSERT INTO dbo.Employees (e_code, e_name, e_designation, e_shop, e_pay_type, e_salary, e_active_yn, e_cre_by)
        VALUES ('TEST01', 'Test Employee', 0, 0, 'Hourly', 50.00, 'Y', 1);
        SET @empId = SCOPE_IDENTITY();
    END

    -- Create
    EXEC dbo.createOrUpdateAttendance 0, @empId, '2026-12-08', '09:00', '17:30', 'Test shift', 1;
    -- Should succeed

    -- Duplicate should fail
    EXEC dbo.createOrUpdateAttendance 0, @empId, '2026-12-08', '10:00', '18:00', '', 1;
    -- Should return: "Attendance for this employee on this date already exists"

    -- End before start should fail
    EXEC dbo.createOrUpdateAttendance 0, @empId, '2026-12-09', '17:00', '09:00', '', 1;
    -- Should return: "End time must be after start time"

ROLLBACK;
GO

-- Reseed identity if table is empty (clean start after tests)
IF NOT EXISTS (SELECT 1 FROM dbo.Attendance)
    DBCC CHECKIDENT ('dbo.Attendance', RESEED, 0);
GO

PRINT '=== Attendance setup complete ===';
