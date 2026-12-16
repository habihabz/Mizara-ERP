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
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-reports' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);

-- Item Margins & Stock: the margins report on its own page (same component, route data tab = 'margins')
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-margins')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Item Margins & Stock', 'qbizo-margins', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-margins' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);

-- Purchase Forecast: sales pace -> days the stock lasts -> suggested quantity (same component, route data tab = 'forecast')
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-forecast')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Purchase Forecast', 'qbizo-forecast', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-forecast' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);

SELECT m_id, m_name, m_link, m_parrent FROM dbo.Menus WHERE m_id = @menuId OR m_link IN ('qbizo-reports', 'qbizo-margins', 'qbizo-forecast');
GO

/* Who may read Qbizo through the server API: an active admin, or an active user whose role has the qbizo-reports, qbizo-margins, qbizo-forecast or qbizo-customers menu. */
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
                          WHERE rm.rm_role = u.u_role_id AND m.m_link IN ('qbizo-reports', 'qbizo-margins', 'qbizo-forecast', 'qbizo-customers')))
    ) THEN 'Y' ELSE 'N' END AS allowed;
END;
GO
