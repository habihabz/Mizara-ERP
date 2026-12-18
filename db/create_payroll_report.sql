-- =============================================================
-- Payroll Report — aggregated attendance + salary calculation
-- Re-runnable: DROP + CREATE.
-- =============================================================

IF OBJECT_ID('dbo.getPayrollReport', 'P') IS NOT NULL DROP PROCEDURE dbo.getPayrollReport;
GO
CREATE PROCEDURE dbo.getPayrollReport
    @employee   INT  = 0,
    @shop       INT  = 0,
    @pay_type   VARCHAR(20) = '',
    @from_date  DATE = NULL,
    @to_date    DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT e.e_id          AS p_employee,
           e.e_code        AS p_employee_code,
           e.e_name        AS p_employee_name,
           e.e_shop        AS p_shop,
           s.s_name        AS p_shop_name,
           e.e_pay_type    AS p_pay_type,
           e.e_salary      AS p_rate,
           COUNT(a.a_id)   AS p_days_worked,
           ISNULL(SUM(a.a_hours), 0) AS p_total_hours,
           CASE
               WHEN e.e_pay_type = 'Hourly'
                   THEN CAST(ISNULL(SUM(a.a_hours), 0) * ISNULL(e.e_salary, 0) AS DECIMAL(12,2))
               WHEN e.e_pay_type = 'Daily'
                   THEN CAST(COUNT(a.a_id) * ISNULL(e.e_salary, 0) AS DECIMAL(12,2))
               WHEN e.e_pay_type = 'Fixed'
                   THEN ISNULL(e.e_salary, 0)
               ELSE 0
           END             AS p_payable
    FROM dbo.Employees e
    LEFT JOIN dbo.Attendance a ON a.a_employee = e.e_id
         AND (@from_date IS NULL OR a.a_date >= @from_date)
         AND (@to_date   IS NULL OR a.a_date <= @to_date)
    LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
    WHERE e.e_active_yn = 'Y'
      AND (@employee = 0 OR e.e_id = @employee)
      AND (@shop     = 0 OR e.e_shop = @shop)
      AND (@pay_type = '' OR e.e_pay_type = @pay_type)
    GROUP BY e.e_id, e.e_code, e.e_name, e.e_shop, s.s_name,
             e.e_pay_type, e.e_salary
    ORDER BY e.e_name;
END
GO

-- ─── Menu registration ──────────────────────────────────────
-- Payroll Report under HR (parent 143), menu id 146
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_id = 146)
BEGIN
    SET IDENTITY_INSERT dbo.Menus ON;
    INSERT INTO dbo.Menus (m_id, m_name, m_type, m_link, m_fa_icon, m_parrent, m_cre_by)
    VALUES (146, 'Payroll Report', 'MenuItem', 'payroll-report', 'fa-money', 143, 1);
    SET IDENTITY_INSERT dbo.Menus OFF;
END

-- Grant to Admin role (1)
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = 146)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu) VALUES (1, 146);
GO
