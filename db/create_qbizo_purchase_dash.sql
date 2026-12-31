/* =====================================================================================================
   Purchase Dashboard (Qbizo purchases and purchase returns, like the sales dashboard). Re-runnable.
   - Web / desktop: Offline ERP > Purchase Dashboard (route qbizo-purchases), admin role; allocate to others in Role Menu.
     Any Offline ERP page gives the role Qbizo access (dbo.checkQbizoAccess).
   - Staff app screen key purchase_dash ("Purchase Dashboard"): admin and Owner roles, on the home grid.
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

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-purchases')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Purchase Dashboard', 'qbizo-purchases', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-purchases' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'purchase_dash')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('purchase_dash', 'Purchase Dashboard', 'Purchases from the till: totals, suppliers, groups, brands, bills', 'fa-shopping-basket', 55);
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT x.role_id, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m
    CROSS JOIN (SELECT 1 AS role_id UNION SELECT r_id FROM dbo.Roles WHERE r_name = 'Owner') x
    WHERE m.mm_key = 'purchase_dash'
      AND NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm WHERE rm.mrm_role = x.role_id AND rm.mrm_menu = m.mm_id);
END
ELSE
    PRINT 'Run create_mobile_menus.sql first (MobileMenus missing).';
GO

-- Offline ERP > Over-purchased Items (route qbizo-overstock, report overPurchase): admin role; the staff app opens it from the Purchase Dashboard.
DECLARE @menuId2 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-overstock')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Over-purchased Items', 'qbizo-overstock', '', @menuId2, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-overstock' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Slow-moving Items (route qbizo-slow-moving, report slowMoving): admin role; the staff app opens it from Stock Ageing / Purchase Dashboard.
DECLARE @menuId3 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-slow-moving')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Slow-moving Items', 'qbizo-slow-moving', '', @menuId3, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-slow-moving' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Dead Stock (route qbizo-dead-stock): admin role; the staff app opens it from Stock Ageing / Purchase Dashboard.
DECLARE @menuId4 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-dead-stock')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Dead Stock', 'qbizo-dead-stock', '', @menuId4, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-dead-stock' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Negative Stock (route qbizo-negative-stock): admin role; the staff app opens it from Stock Ageing / Purchase Dashboard.
DECLARE @menuId5 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-negative-stock')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Negative Stock', 'qbizo-negative-stock', '', @menuId5, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-negative-stock' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Business Ledger (route qbizo-ledger, report ledger): admin role; the staff app opens it from Cash & Bank.
DECLARE @menuId6 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-ledger')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Business Ledger', 'qbizo-ledger', '', @menuId6, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-ledger' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Supplier Payments (route qbizo-supplier-payments, Qbizo reports supplierPayments / supplierStatement):
-- admin role; the staff app opens it from the Purchase Dashboard and Cash & Bank.
DECLARE @menuId7 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-supplier-payments')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Supplier Payments', 'qbizo-supplier-payments', '', @menuId7, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-supplier-payments' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Supplier Payment History (route qbizo-supplier-payment-history, Qbizo report supplierPaymentHistory + ERP payments
-- and purchase money): admin role; the staff app opens it from Supplier Payments.
DECLARE @menuId8 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-supplier-payment-history')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Supplier Payment History', 'qbizo-supplier-payment-history', '', @menuId8, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-supplier-payment-history' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Offline ERP > Sales Invoice Analysis (route qbizo-sales-invoices, Qbizo reports salesInvoices / salesInvoiceLines): every bill
-- with deleted ones highlighted; admin role; the staff app opens it from the Sales tab (mobile key shop_sales).
DECLARE @menuId9 INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-sales-invoices')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Sales Invoice Analysis', 'qbizo-sales-invoices', '', @menuId9, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'qbizo-sales-invoices' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- Supplier bills paid from purchase money (PurchaseAdvanceBills) dated @from_date .. @to_date, newest first, for the Supplier
-- Payments report (merged with the Qbizo supplier accounts by supplier name). posted_yn = 'Y': the purchase is already keyed
-- into the books (Qbizo), so the report does not count that payment again.
CREATE OR ALTER PROCEDURE dbo.getSupplierAdvancePayments
    @from_date DATE,
    @to_date DATE
AS
BEGIN
    SET NOCOUNT ON;
    SELECT b.pab_id AS id, b.pab_advance AS advance_id, CONVERT(VARCHAR(10), ISNULL(b.pab_date, pa.pa_date), 120) AS date,
           ISNULL(NULLIF(LTRIM(RTRIM(sp.s_name)), N''), LTRIM(RTRIM(ISNULL(b.pab_supplier_name, N'')))) AS supplier,
           ISNULL(b.pab_bill_no, N'') AS bill_no, CAST(ISNULL(b.pab_bill_amount, 0) AS DECIMAL(18,2)) AS bill_amount,
           CAST(ISNULL(b.pab_paid_amount, 0) AS DECIMAL(18,2)) AS paid_amount, ISNULL(pa.pa_person, N'') AS person,
           pa.pa_status AS status, ISNULL(pa.pa_posted_yn, 'N') AS posted_yn
    FROM dbo.PurchaseAdvanceBills b
    JOIN dbo.PurchaseAdvances pa ON pa.pa_id = b.pab_advance
    LEFT JOIN dbo.Suppliers sp ON sp.s_id = b.pab_supplier
    WHERE ISNULL(b.pab_date, pa.pa_date) >= @from_date AND ISNULL(b.pab_date, pa.pa_date) <= @to_date
    ORDER BY ISNULL(b.pab_date, pa.pa_date) DESC, b.pab_id DESC;
END
GO

SELECT m_id, m_name, m_link FROM dbo.Menus WHERE m_link IN ('qbizo-purchases', 'qbizo-overstock', 'qbizo-slow-moving', 'qbizo-dead-stock', 'qbizo-negative-stock', 'qbizo-ledger', 'qbizo-supplier-payments');
SELECT mm_id, mm_key, mm_name FROM dbo.MobileMenus WHERE mm_key = 'purchase_dash';
GO
