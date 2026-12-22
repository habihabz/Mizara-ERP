/*
  Staff mobile app screen "Stock Ageing" (key stock_ageing): Qbizo stock by how long it has been in the shop (FIFO),
  filtered by the day it came in, category and ageing days; same report as the web page Offline ERP > Stock Ageing
  (route qbizo-ageing, create_qbizo_menu.sql).
  Given to role 1 (admin) only, on the home screen; allocate to other roles in Masters > Mobile Menu Allocation.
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

SELECT mm_id, mm_key, mm_name FROM dbo.MobileMenus WHERE mm_key = 'stock_ageing';
GO
