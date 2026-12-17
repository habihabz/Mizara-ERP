/* =====================================================================================================
   Offline ERP > Cash & Bank (route qbizo-cash-bank) and Reorder by Supplier (route qbizo-reorder). Re-runnable.
   Both read Qbizo (reports cashBank, supplierReorder) through the server or the desktop app; no ERP tables.
   dbo.checkQbizoAccess: any Offline ERP page (m_link 'qbizo-%') now gives access, so new Qbizo pages need no change here.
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

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-cash-bank')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Cash & Bank', 'qbizo-cash-bank', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-reorder')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Reorder by Supplier', 'qbizo-reorder', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link IN ('qbizo-cash-bank', 'qbizo-reorder') AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

/* Who may read Qbizo through the server API: an active admin, or an active user whose role has any Offline ERP (Qbizo) page. */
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

SELECT m_id, m_name, m_link, m_parrent FROM dbo.Menus WHERE m_link IN ('qbizo-cash-bank', 'qbizo-reorder');
GO
