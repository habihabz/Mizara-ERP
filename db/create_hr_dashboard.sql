-- =============================================================
-- HR Dashboard — monthly headcount, worked hours and salary expense
-- One row per month, oldest first; the last row is the selected month.
--   @shop    0 = all shops
--   @month   'yyyy-MM' (blank = current Gulf month)
--   @months  how many months of trend (1..36, default 12)
-- Salary expense per month = Fixed monthly salaries (active employees who had joined
-- by month end) + attendance pay (Hourly: hours x rate, Daily: days x rate; reported
-- in hd_hourly_salary). Same rule as getPayrollReport and getSalarySheet.
-- Re-runnable.
-- =============================================================
CREATE OR ALTER PROCEDURE dbo.getHrDashboard
    @shop    INT        = 0,
    @month   VARCHAR(7) = '',
    @months  INT        = 12
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @end DATE = CASE WHEN ISNULL(@month, '') = ''
                             THEN EOMONTH(CAST(dbo.GetGulfTime() AS DATE))
                             ELSE EOMONTH(CAST(@month + '-01' AS DATE)) END;
    IF @months IS NULL OR @months < 1 SET @months = 12;
    IF @months > 36 SET @months = 36;

    ;WITH n AS (
        SELECT 0 AS i UNION ALL SELECT i + 1 FROM n WHERE i + 1 < @months
    ), mon AS (
        SELECT DATEFROMPARTS(YEAR(d), MONTH(d), 1) AS m_start, EOMONTH(d) AS m_end
        FROM (SELECT DATEADD(MONTH, -i, @end) AS d FROM n) x
    )
    SELECT FORMAT(mon.m_start, 'yyyy-MM')                         AS hd_month,
           FORMAT(mon.m_start, 'MMM yyyy')                        AS hd_month_name,
           ISNULL(emp.headcount, 0)                               AS hd_employees,
           ISNULL(emp.fixed_count, 0)                             AS hd_fixed_employees,
           ISNULL(emp.hourly_count, 0)                            AS hd_hourly_employees,
           ISNULL(att.worked_employees, 0)                        AS hd_worked_employees,
           ISNULL(att.days, 0)                                    AS hd_attendance_days,
           CAST(ISNULL(att.hours, 0) AS DECIMAL(12,2))            AS hd_total_hours,
           CAST(ISNULL(emp.fixed_salary, 0) AS DECIMAL(14,2))     AS hd_fixed_salary,
           CAST(ISNULL(att.hourly_salary, 0) AS DECIMAL(14,2))    AS hd_hourly_salary,
           CAST(ISNULL(emp.fixed_salary, 0) + ISNULL(att.hourly_salary, 0) AS DECIMAL(14,2)) AS hd_total_salary
    FROM mon
    OUTER APPLY (
        SELECT COUNT(*)                                                          AS headcount,
               SUM(CASE WHEN e.e_pay_type = 'Fixed'  THEN 1 ELSE 0 END)          AS fixed_count,
               SUM(CASE WHEN e.e_pay_type <> 'Fixed' THEN 1 ELSE 0 END)          AS hourly_count,
               SUM(CASE WHEN e.e_pay_type = 'Fixed'  THEN ISNULL(e.e_salary, 0) ELSE 0 END) AS fixed_salary
        FROM dbo.Employees e
        WHERE e.e_active_yn = 'Y'
          AND (@shop = 0 OR e.e_shop = @shop)
          AND (e.e_join_date IS NULL OR e.e_join_date <= mon.m_end)
    ) emp
    OUTER APPLY (
        SELECT COUNT(DISTINCT a.a_employee)                                      AS worked_employees,
               COUNT(*)                                                          AS days,
               SUM(a.a_hours)                                                    AS hours,
               SUM(CASE WHEN e.e_pay_type = 'Hourly' THEN ISNULL(a.a_hours, 0) * ISNULL(e.e_salary, 0)
                        WHEN e.e_pay_type = 'Daily'  THEN ISNULL(e.e_salary, 0) ELSE 0 END)         AS hourly_salary
        FROM dbo.Attendance a
        JOIN dbo.Employees e ON e.e_id = a.a_employee
        WHERE a.a_date BETWEEN mon.m_start AND mon.m_end
          AND e.e_active_yn = 'Y'
          AND (@shop = 0 OR e.e_shop = @shop)
    ) att
    ORDER BY mon.m_start
    OPTION (MAXRECURSION 40);
END
GO

/* ---------------- Menu: HR > HR Dashboard (granted to Admin role 1) ---------------- */
DECLARE @hrMenuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');
DECLARE @dashMenuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_link = 'hr-dashboard');

IF @hrMenuId IS NOT NULL AND @dashMenuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('HR Dashboard', 'hr-dashboard', 'fa-line-chart', @hrMenuId, 'MenuItem', 1, dbo.GetGulfTime());
    SET @dashMenuId = CAST(SCOPE_IDENTITY() AS INT);
END;

IF @dashMenuId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @dashMenuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @dashMenuId, 1, dbo.GetGulfTime());
GO
