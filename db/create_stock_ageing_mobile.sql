/*
  Staff mobile app screen "Stock Ageing" (key stock_ageing): Qbizo stock by how long it has been in the shop (FIFO),
  filtered by the day it came in, category and ageing days; same report as the web page Offline ERP > Stock Ageing
  (route qbizo-ageing, create_qbizo_menu.sql).
  Given to role 1 (admin) and the Owner role (web page + app screen, on the home screen); allocate to other roles in
  Masters > Mobile Menu Allocation. Run after create_qbizo_menu.sql (it makes the qbizo-ageing web page).
  The role also needs Qbizo access (any web page with m_link LIKE 'qbizo-%', see checkQbizoAccess).
  Safe to re-run.
*/
IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'stock_ageing')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('stock_ageing', 'Stock Ageing', 'Stock by age: came-in dates, category, ageing days', 'fa-hourglass-half', 22);
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu
                   WHERE m.mm_key = 'stock_ageing' AND rm.mrm_role = 1)
        INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
        SELECT 1, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m WHERE m.mm_key = 'stock_ageing';
END
ELSE
    PRINT 'Run create_mobile_menus.sql first (MobileMenus missing).';
GO

-- Owner role: the web Stock Ageing page (and its Offline ERP parent) and the app screen.
DECLARE @owner INT = (SELECT TOP 1 r_id FROM dbo.Roles WHERE r_name = 'Owner');
DECLARE @page INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_link = 'qbizo-ageing');
DECLARE @parent INT = (SELECT m_parrent FROM dbo.Menus WHERE m_id = @page);
IF @owner IS NOT NULL AND @page IS NOT NULL
BEGIN
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
    SELECT @owner, x.m, 1, dbo.GetGulfTime() FROM (VALUES (@parent), (@page)) x(m)
    WHERE x.m IS NOT NULL AND x.m > 0 AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = @owner AND r.rm_menu = x.m);
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT @owner, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m
    WHERE m.mm_key = 'stock_ageing' AND NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu r WHERE r.mrm_role = @owner AND r.mrm_menu = m.mm_id);
END
ELSE
    PRINT 'Owner role or qbizo-ageing page not found: Owner not given Stock Ageing.';
GO

SELECT mm_id, mm_key, mm_name FROM dbo.MobileMenus WHERE mm_key = 'stock_ageing';
SELECT 'web' AS kind, rm.rm_role AS role, m.m_link AS item FROM dbo.RoleMenu rm JOIN dbo.Menus m ON m.m_id = rm.rm_menu WHERE m.m_link = 'qbizo-ageing'
UNION ALL
SELECT 'app', r.mrm_role, m.mm_key FROM dbo.MobileRoleMenu r JOIN dbo.MobileMenus m ON m.mm_id = r.mrm_menu WHERE m.mm_key = 'stock_ageing';
GO
