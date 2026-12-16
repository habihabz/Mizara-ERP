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
           e.e_shop     AS a_shop,
           s.s_name     AS a_shop_name,
           e.e_pay_type AS a_pay_type,
           e.e_salary   AS a_salary,
           u.u_name     AS a_cre_by_name
    FROM dbo.Attendance a
    INNER JOIN dbo.Employees e ON e.e_id = a.a_employee
    LEFT  JOIN dbo.Shops     s ON s.s_id = e.e_shop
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
           e.e_shop     AS a_shop,
           s.s_name     AS a_shop_name,
           e.e_pay_type AS a_pay_type,
           e.e_salary   AS a_salary,
           u.u_name     AS a_cre_by_name
    FROM dbo.Attendance a
    INNER JOIN dbo.Employees e ON e.e_id = a.a_employee
    LEFT  JOIN dbo.Shops     s ON s.s_id = e.e_shop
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
    @a_cre_by       INT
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
        INSERT INTO dbo.Attendance (a_employee, a_date, a_start_time, a_end_time, a_remarks, a_cre_by)
        VALUES (@a_employee, @a_date, @a_start_time, @a_end_time, @a_remarks, @a_cre_by);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        UPDATE dbo.Attendance
        SET a_employee   = @a_employee,
            a_date       = @a_date,
            a_start_time = @a_start_time,
            a_end_time   = @a_end_time,
            a_remarks    = @a_remarks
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
