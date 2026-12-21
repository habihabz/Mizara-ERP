/*
  Staff mobile app screen "Customers" (key qbizo_customers): Qbizo customers and WhatsApp community invites,
  same data as the web page Offline ERP > Qbizo Customers (create_whatsapp_invites.sql).
  Given to role 1 (admin) only, as a drawer entry; allocate to other roles in Masters > Mobile Menu Allocation.
  The role also needs Qbizo access (any web page with m_link LIKE 'qbizo-%', see checkQbizoAccess).
  Safe to re-run.
*/
IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'qbizo_customers')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('qbizo_customers', 'Customers', 'Qbizo customers and WhatsApp community invites', 'fa-whatsapp', 85);
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu
                   WHERE m.mm_key = 'qbizo_customers' AND rm.mrm_role = 1)
        INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
        SELECT 1, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m WHERE m.mm_key = 'qbizo_customers';
END
ELSE
    PRINT 'Run create_mobile_menus.sql first (MobileMenus missing).';
GO

SELECT mm_id, mm_key, mm_name FROM dbo.MobileMenus WHERE mm_key = 'qbizo_customers';
GO
