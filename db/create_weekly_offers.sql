/*
  Weekly Offer Picker: from the stock in hand (Qbizo "ageing" report), the items of each group that can take this
  week's offer % without going below the purchase price, ranked by age, slow selling, stock value and margin.
  Web page Offline ERP > Weekly Offer Picker (route qbizo-offers, QbizoReportsComponent tab 'offers') and staff-app
  screen weekly_offers. Given to every role that has Stock Ageing (web page / app screen). Run after
  create_qbizo_menu.sql and create_stock_ageing_mobile.sql. Safe to re-run.
*/
SET NOCOUNT ON;

DECLARE @parent INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF @parent IS NULL
    THROW 50000, 'Run create_qbizo_menu.sql first (Offline ERP menu missing).', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-offers')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Weekly Offer Picker', 'qbizo-offers', '', @parent, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT x.role_id, m.m_id, 1, dbo.GetGulfTime()
FROM dbo.Menus m
CROSS JOIN (SELECT 1 AS role_id UNION SELECT r.rm_role FROM dbo.RoleMenu r JOIN dbo.Menus mm ON mm.m_id = r.rm_menu WHERE mm.m_link = 'qbizo-ageing') x
WHERE m.m_link = 'qbizo-offers' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = x.role_id AND r.rm_menu = m.m_id);

IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'weekly_offers')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('weekly_offers', 'Weekly Offers', 'Items per group that can take this week''s offer %', 'fa-tags', 23);
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT x.mrm_role, m.mm_id, m.mm_sort, 'Y'
    FROM dbo.MobileMenus m
    CROSS JOIN (SELECT DISTINCT r.mrm_role FROM dbo.MobileRoleMenu r JOIN dbo.MobileMenus s ON s.mm_id = r.mrm_menu WHERE s.mm_key = 'stock_ageing') x
    WHERE m.mm_key = 'weekly_offers'
      AND NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu r WHERE r.mrm_role = x.mrm_role AND r.mrm_menu = m.mm_id);
END
GO

SELECT 'web' AS kind, rm.rm_role AS role, m.m_link AS item FROM dbo.RoleMenu rm JOIN dbo.Menus m ON m.m_id = rm.rm_menu WHERE m.m_link = 'qbizo-offers'
UNION ALL
SELECT 'app', r.mrm_role, m.mm_key FROM dbo.MobileRoleMenu r JOIN dbo.MobileMenus m ON m.mm_id = r.mrm_menu WHERE m.mm_key = 'weekly_offers';
GO
