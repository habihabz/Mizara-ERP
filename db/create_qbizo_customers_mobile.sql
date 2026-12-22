/*
  Staff mobile app screen "Customers" (key qbizo_customers): Qbizo customers and WhatsApp community invites,
  same data as the web page Offline ERP > Qbizo Customers (create_whatsapp_invites.sql).
  Given to role 1 (admin) and the Owner role, as a drawer entry; allocate to other roles in Masters > Mobile Menu Allocation.
  The role also needs Qbizo access (any web page with m_link LIKE 'qbizo-%', see checkQbizoAccess).
  Safe to re-run.
*/
IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'qbizo_customers')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('qbizo_customers', 'Customers', 'Qbizo customers and WhatsApp community invites', 'fa-whatsapp', 85);
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT x.role_id, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m
    CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner') x
    WHERE m.mm_key = 'qbizo_customers'
      AND NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm WHERE rm.mrm_role = x.role_id AND rm.mrm_menu = m.mm_id);
END
ELSE
    PRINT 'Run create_mobile_menus.sql first (MobileMenus missing).';
GO

SELECT mm_id, mm_key, mm_name FROM dbo.MobileMenus WHERE mm_key = 'qbizo_customers';
GO
