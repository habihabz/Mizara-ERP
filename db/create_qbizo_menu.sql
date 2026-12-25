/* =====================================================================================================
   Offline ERP (Qbizo) reports — menu + access check. Re-runnable.
   The page (route qbizo-reports) reads the Qbizo shop-billing database through the server (QbizoController, over
   the WireGuard tunnel to the shop) or through the Mizara ERP desktop app. No tables on the ERP side;
   dbo.checkQbizoAccess decides who may call the server API. "start" (the desktop chooser) is reached after login and from
   the top bar "Apps" link, so it needs no menu row.
   ===================================================================================================== */
SET NOCOUNT ON;

DECLARE @menuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF @menuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Offline ERP', '', 'fa-desktop', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @menuId = CAST(SCOPE_IDENTITY() AS INT);
END;
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @menuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @menuId, 1, dbo.GetGulfTime());

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-reports')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Qbizo Sales Reports', 'qbizo-reports', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
-- Given to role 1 and the Owner role.
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner') x
WHERE m.m_link = 'qbizo-reports' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

-- Item Margins & Stock: the margins report on its own page (same component, route data tab = 'margins').
-- Given to role 1 and the Owner role.
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-margins')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Item Margins & Stock', 'qbizo-margins', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner') x
WHERE m.m_link = 'qbizo-margins' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

-- Purchase Forecast: sales pace -> days the stock lasts -> suggested quantity (same component, route data tab = 'forecast').
-- Given to role 1 and the Owner role.
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-forecast')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Purchase Forecast', 'qbizo-forecast', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner') x
WHERE m.m_link = 'qbizo-forecast' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

-- Stock Ageing: FIFO stock age, filtered by the day the stock came in, category and ageing days (same component, route data tab = 'ageing').
-- Given to role 1 and to every role that already has Item Margins & Stock.
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-ageing')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Stock Ageing', 'qbizo-ageing', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r.rm_role FROM dbo.RoleMenu r JOIN dbo.Menus mm ON mm.m_id = r.rm_menu WHERE mm.m_link = 'qbizo-margins') x
WHERE m.m_link = 'qbizo-ageing' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

-- Sales by Category, Group & Brand: sales, profit and GP % per category / group / brand, per month / week / day, against the
-- previous period (same component, route data tab = 'mix'). Given to role 1, the Owner role and every role that has Qbizo Sales Reports.
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-sales-mix')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Sales by Category & Brand', 'qbizo-sales-mix', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner'
            UNION SELECT r.rm_role FROM dbo.RoleMenu r JOIN dbo.Menus mm ON mm.m_id = r.rm_menu WHERE mm.m_link = 'qbizo-reports') x
WHERE m.m_link = 'qbizo-sales-mix' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

-- Sales by Supplier: each sale goes to the supplier its batch was bought from; contribution, profit, GP % per supplier
-- and its items (same component, route data tab = 'suppliers'). Given to role 1, the Owner role and every role that has Qbizo Sales Reports.
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-supplier-sales')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Sales by Supplier', 'qbizo-supplier-sales', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner'
            UNION SELECT r.rm_role FROM dbo.RoleMenu r JOIN dbo.Menus mm ON mm.m_id = r.rm_menu WHERE mm.m_link = 'qbizo-reports') x
WHERE m.m_link = 'qbizo-supplier-sales' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

-- Owner also needs the Offline ERP parent menu to see its pages in the sidebar.
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT r.r_id, @menuId, 1, dbo.GetGulfTime() FROM dbo.Roles r
WHERE r.r_name = 'Owner' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu x WHERE x.rm_role = r.r_id AND x.rm_menu = @menuId);

SELECT m_id, m_name, m_link, m_parrent FROM dbo.Menus WHERE m_id = @menuId OR m_link IN ('qbizo-reports', 'qbizo-margins', 'qbizo-forecast', 'qbizo-ageing', 'qbizo-sales-mix', 'qbizo-supplier-sales');
GO

/* Who may read Qbizo through the server API: an active admin, or an active user whose role has the qbizo-reports, qbizo-margins, qbizo-forecast, qbizo-customers or qbizo-items menu. */
CREATE OR ALTER PROCEDURE dbo.checkQbizoAccess
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM dbo.Users u
        WHERE u.u_username = @username AND ISNULL(u.u_active_yn, 'Y') = 'Y'
          AND (u.u_is_admin = 'Y'
               OR EXISTS (SELECT 1 FROM dbo.RoleMenu rm JOIN dbo.Menus m ON m.m_id = rm.rm_menu
                          WHERE rm.rm_role = u.u_role_id AND m.m_link LIKE 'qbizo-%'))
    ) THEN 'Y' ELSE 'N' END AS allowed;
END;
GO
