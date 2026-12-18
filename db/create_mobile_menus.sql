-- =============================================================
-- Mobile menu allocation: which staff-app screens each role sees, and their order on the home page.
--   * MobileMenus     (mm_)  one row per screen of the staff mobile app (mm_key = the app's screen key).
--   * MobileRoleMenu  (mrm_) screens given to a role; mrm_sort = order, mrm_home_yn = tile on the home page
--     (N = only in the drawer).
--   * Admin users (u_is_admin = 'Y') always get every active screen.
--   * Requests from the app (X-Mobile-Key) to a screen's API are refused when the role lacks it
--     (server attribute [MobileMenu("key")] → dbo.checkMobileMenu).
-- First run: every existing role gets every screen, so nothing changes until an admin edits the allocation.
-- Re-runnable.
-- =============================================================
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID('dbo.MobileMenus', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.MobileMenus (
        mm_id           INT IDENTITY(1,1) PRIMARY KEY,
        mm_key          VARCHAR(50) NOT NULL CONSTRAINT UQ_MobileMenus_Key UNIQUE,
        mm_name         NVARCHAR(100) NOT NULL,
        mm_description  NVARCHAR(200) NULL,
        mm_icon         VARCHAR(50) NULL,          -- Font Awesome 4 icon for the ERP page
        mm_sort         INT NOT NULL CONSTRAINT DF_MobileMenus_Sort DEFAULT (0),
        mm_active_yn    CHAR(1) NOT NULL CONSTRAINT DF_MobileMenus_Active DEFAULT ('Y'),
        mm_cre_by       INT NOT NULL CONSTRAINT DF_MobileMenus_CreBy DEFAULT (1),
        mm_cre_date     DATETIME NOT NULL CONSTRAINT DF_MobileMenus_CreDate DEFAULT (dbo.GetGulfTime())
    );
END
GO

IF OBJECT_ID('dbo.MobileRoleMenu', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.MobileRoleMenu (
        mrm_id          INT IDENTITY(1,1) PRIMARY KEY,
        mrm_role        INT NOT NULL,
        mrm_menu        INT NOT NULL CONSTRAINT FK_MobileRoleMenu_Menu REFERENCES dbo.MobileMenus(mm_id),
        mrm_sort        INT NOT NULL CONSTRAINT DF_MobileRoleMenu_Sort DEFAULT (0),
        mrm_home_yn     CHAR(1) NOT NULL CONSTRAINT DF_MobileRoleMenu_Home DEFAULT ('Y'),
        mrm_cre_by      INT NOT NULL CONSTRAINT DF_MobileRoleMenu_CreBy DEFAULT (1),
        mrm_cre_date    DATETIME NOT NULL CONSTRAINT DF_MobileRoleMenu_CreDate DEFAULT (dbo.GetGulfTime()),
        CONSTRAINT UQ_MobileRoleMenu UNIQUE (mrm_role, mrm_menu)
    );
END
GO

-- ─── Screens of the staff app (keys must match the app) ──────
MERGE dbo.MobileMenus AS t
USING (VALUES
    ('cash_bank',     'Cash & Bank',     'Cash box and bank balances from the till',        'fa-university',      10),
    ('reorder',       'Reorder',         'Out-of-stock items by cheapest supplier',         'fa-truck',           20),
    ('my_attendance', 'My Attendance & Pay', 'Start / end my day, my pay, advances, payslips', 'fa-id-card-o',     5),
    ('attendance',    'Attendance',      'Staff start / end times (supervisors)',          'fa-clock-o',         30),
    ('staff_salary',  'Staff Salary',    'Salary sheet, advances, purchases, release (supervisors)',         'fa-calculator',      40),
    ('shop_sales',    'Shop Sales',      'Till sales reports',                              'fa-line-chart',      50),
    ('items',         'Items & Stock',   'Item search, barcode scan, stock, suppliers',     'fa-cubes',           60),
    ('new_purchase',  'New Purchase',    'Enter purchase money and bills',                  'fa-cart-plus',       70),
    ('purchases',     'Purchases',       'Purchase money list',                             'fa-shopping-bag',    80),
    ('add_expense',   'Add Expense',     'Enter a cash or bank expense',                    'fa-money',           90),
    ('expenses',      'Expenses',        'Expense list',                                    'fa-list-alt',       100),
    ('online_orders', 'Online Orders',   'Online shop orders',                              'fa-globe',          110),
    ('ai_assistant',  'AI Assistant',    'Ask questions about the business',                'fa-magic',          120),
    ('all_menus',     'All Menus',       'ERP web menus of the role',                       'fa-th',             130)
) AS s (k, n, d, i, o)
ON t.mm_key = s.k
WHEN MATCHED THEN UPDATE SET mm_name = s.n, mm_description = s.d, mm_icon = s.i, mm_sort = s.o
WHEN NOT MATCHED THEN INSERT (mm_key, mm_name, mm_description, mm_icon, mm_sort) VALUES (s.k, s.n, s.d, s.i, s.o);
GO

-- First run only: give every role every screen (keeps today's behaviour). A role that already has
-- allocations is left alone; a screen added later must be given to roles on the allocation page.
IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu)
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT r.r_id, m.mm_id, m.mm_sort, 'Y' FROM dbo.Roles r CROSS JOIN dbo.MobileMenus m;
GO

-- My Attendance & Pay (added later): every staff member needs it, so give it to every role once.
IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu WHERE m.mm_key = 'my_attendance')
    INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
    SELECT r.r_id, m.mm_id, m.mm_sort, 'Y' FROM dbo.Roles r CROSS JOIN dbo.MobileMenus m WHERE m.mm_key = 'my_attendance';
GO

-- ─── All screens with what @role has (allocation page) ───────
CREATE OR ALTER PROCEDURE dbo.getMobileRoleMenus
    @role INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.mm_id, m.mm_key, m.mm_name, m.mm_description, m.mm_icon, m.mm_active_yn,
           CASE WHEN rm.mrm_id IS NULL THEN 'N' ELSE 'Y' END AS allocated_yn,
           ISNULL(rm.mrm_sort, m.mm_sort) AS sort,
           ISNULL(rm.mrm_home_yn, 'Y') AS home_yn
    FROM dbo.MobileMenus m
    LEFT JOIN dbo.MobileRoleMenu rm ON rm.mrm_menu = m.mm_id AND rm.mrm_role = @role
    ORDER BY CASE WHEN rm.mrm_id IS NULL THEN 1 ELSE 0 END, ISNULL(rm.mrm_sort, m.mm_sort), m.mm_name;
END
GO

-- ─── Save a role's screens: @json = [{ "mm_id": 1, "sort": 10, "home_yn": "Y" }, ...] (full list) ───
CREATE OR ALTER PROCEDURE dbo.saveMobileRoleMenus
    @role INT,
    @json NVARCHAR(MAX),
    @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE r_id = @role)
    BEGIN SELECT 0 AS id, 'Please select a role' AS message; RETURN; END
    IF ISJSON(ISNULL(@json, '')) = 0
    BEGIN SELECT 0 AS id, 'Invalid screen list' AS message; RETURN; END

    DECLARE @rows TABLE (menu INT PRIMARY KEY, sort INT, home CHAR(1));
    INSERT INTO @rows (menu, sort, home)
    SELECT j.mm_id, MIN(ISNULL(j.sort, 0)), MAX(CASE WHEN j.home_yn = 'N' THEN 'N' ELSE 'Y' END)
    FROM OPENJSON(@json) WITH (mm_id INT '$.mm_id', sort INT '$.sort', home_yn CHAR(1) '$.home_yn') j
    WHERE EXISTS (SELECT 1 FROM dbo.MobileMenus m WHERE m.mm_id = j.mm_id)
    GROUP BY j.mm_id;

    BEGIN TRAN;
        DELETE rm FROM dbo.MobileRoleMenu rm
        WHERE rm.mrm_role = @role AND NOT EXISTS (SELECT 1 FROM @rows r WHERE r.menu = rm.mrm_menu);

        UPDATE rm SET mrm_sort = r.sort, mrm_home_yn = r.home
        FROM dbo.MobileRoleMenu rm JOIN @rows r ON r.menu = rm.mrm_menu
        WHERE rm.mrm_role = @role;

        INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn, mrm_cre_by)
        SELECT @role, r.menu, r.sort, r.home, ISNULL(@user, 1) FROM @rows r
        WHERE NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu x WHERE x.mrm_role = @role AND x.mrm_menu = r.menu);
    COMMIT;

    SELECT @role AS id, CONCAT('Saved: ', (SELECT COUNT(*) FROM @rows), ' screen(s)') AS message;
END
GO

-- ─── The signed-in user's screens, in order (mobile app) ─────
CREATE OR ALTER PROCEDURE dbo.getMyMobileMenus
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @role INT, @admin CHAR(1);
    SELECT @role = u.u_role_id, @admin = ISNULL(u.u_is_admin, 'N')
    FROM dbo.Users u WHERE u.u_username = @username AND ISNULL(u.u_active_yn, 'Y') = 'Y';

    IF @admin = 'Y'
        SELECT m.mm_key, m.mm_name, ISNULL(rm.mrm_sort, m.mm_sort) AS sort, ISNULL(rm.mrm_home_yn, 'Y') AS home_yn
        FROM dbo.MobileMenus m
        LEFT JOIN dbo.MobileRoleMenu rm ON rm.mrm_menu = m.mm_id AND rm.mrm_role = @role
        WHERE m.mm_active_yn = 'Y'
        ORDER BY ISNULL(rm.mrm_sort, m.mm_sort), m.mm_name;
    ELSE
        SELECT m.mm_key, m.mm_name, rm.mrm_sort AS sort, rm.mrm_home_yn AS home_yn
        FROM dbo.MobileRoleMenu rm
        JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu AND m.mm_active_yn = 'Y'
        WHERE rm.mrm_role = @role
        ORDER BY rm.mrm_sort, m.mm_name;
END
GO

-- ─── Has @username any of @keys (comma separated)? → allowed Y/N ───
CREATE OR ALTER PROCEDURE dbo.checkMobileMenu
    @username NVARCHAR(100),
    @keys     VARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM dbo.Users u
        WHERE u.u_username = @username AND ISNULL(u.u_active_yn, 'Y') = 'Y'
          AND (u.u_is_admin = 'Y'
               OR EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm
                          JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu AND m.mm_active_yn = 'Y'
                          WHERE rm.mrm_role = u.u_role_id
                            AND m.mm_key IN (SELECT LTRIM(RTRIM(Item)) FROM dbo.SplitString(@keys))))
    ) THEN 'Y' ELSE 'N' END AS allowed;
END
GO

-- ─── Menu: Masters > Mobile Menu Allocation (granted to Admin role 1) ───
DECLARE @parent INT = (SELECT TOP 1 m_parrent FROM dbo.Menus WHERE m_link = 'menuallocation');
DECLARE @id INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_link = 'mobile-menu-allocation');
IF @id IS NULL AND @parent IS NOT NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Mobile Menu Allocation', 'mobile-menu-allocation', 'fa-mobile', @parent, 'MenuItem', 1, dbo.GetGulfTime());
    SET @id = CAST(SCOPE_IDENTITY() AS INT);
END
IF @id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @id)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @id, 1, dbo.GetGulfTime());
SELECT m_id, m_name, m_link, m_parrent FROM dbo.Menus WHERE m_link = 'mobile-menu-allocation';
GO
