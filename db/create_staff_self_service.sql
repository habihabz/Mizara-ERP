-- =============================================================
-- Staff self-service (mobile "My Attendance & Pay")
--   * every staff member (Employees.e_user = their login) sees only their own attendance, advances,
--     staff purchases, this month's pay so far and released payslips
--   * they can only START / END their own day; START is allowed only inside the shop:
--       GPS within Shops.s_geofence_m of the shop pin, or connected through the shop internet (public IP in s_wifi_ips)
--   * admins / StaffSupervisor option enter or edit anyone's attendance (create_attendance.sql, create_staff_salary.sql)
-- Run after create_attendance.sql and create_staff_salary.sql. Re-runnable.
-- =============================================================
SET QUOTED_IDENTIFIER ON;
GO

-- ─── Shop location (geofence) and shop internet IPs ───
IF COL_LENGTH('dbo.Shops', 's_latitude') IS NULL
    ALTER TABLE dbo.Shops ADD s_latitude DECIMAL(9,6) NULL, s_longitude DECIMAL(9,6) NULL;
IF COL_LENGTH('dbo.Shops', 's_geofence_m') IS NULL
    ALTER TABLE dbo.Shops ADD s_geofence_m INT NOT NULL CONSTRAINT DF_Shops_Geofence DEFAULT (100);
IF COL_LENGTH('dbo.Shops', 's_wifi_ips') IS NULL
    ALTER TABLE dbo.Shops ADD s_wifi_ips NVARCHAR(200) NULL;   -- comma separated public IPs of the shop internet
GO

CREATE OR ALTER PROCEDURE dbo.getShopLocations
AS
BEGIN
    SET NOCOUNT ON;
    SELECT s.s_id, s.s_name, s.s_active_yn, s.s_latitude, s.s_longitude, s.s_geofence_m, s.s_wifi_ips,
           (SELECT COUNT(*) FROM dbo.Employees e WHERE e.e_shop = s.s_id AND e.e_active_yn = 'Y') AS s_staff_count
    FROM dbo.Shops s
    ORDER BY s.s_active_yn DESC, s.s_name;
END
GO

CREATE OR ALTER PROCEDURE dbo.updateShopLocation
    @id       INT,
    @lat      DECIMAL(9,6) = NULL,
    @lng      DECIMAL(9,6) = NULL,
    @radius   INT = 100,
    @ips      NVARCHAR(200) = '',
    @user     INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @ips = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(ISNULL(@ips, ''), CHAR(13), ','), CHAR(10), ','), CHAR(9), ','))), '');
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @id) BEGIN SELECT 0 AS id, 'Shop not found' AS message; RETURN; END
    IF (@lat IS NULL AND @lng IS NOT NULL) OR (@lat IS NOT NULL AND @lng IS NULL) BEGIN SELECT 0 AS id, 'Enter both latitude and longitude' AS message; RETURN; END
    IF @lat IS NOT NULL AND (@lat NOT BETWEEN -90 AND 90 OR @lng NOT BETWEEN -180 AND 180 OR (@lat = 0 AND @lng = 0))
    BEGIN SELECT 0 AS id, 'Latitude / longitude is not valid' AS message; RETURN; END
    IF ISNULL(@radius, 0) NOT BETWEEN 20 AND 2000 BEGIN SELECT 0 AS id, 'Allowed distance must be 20 – 2000 metres' AS message; RETURN; END

    UPDATE dbo.Shops SET s_latitude = @lat, s_longitude = @lng, s_geofence_m = @radius, s_wifi_ips = @ips WHERE s_id = @id;
    SELECT @id AS id, 'Shop location saved' AS message;
END
GO

-- Shops a staff member may start their day at: home shop (Employees.e_shop) + EmployeeShops. Active shops only.
CREATE OR ALTER FUNCTION dbo.fn_employeeShops (@employee INT)
RETURNS TABLE
AS
RETURN
(
    SELECT s.s_id, s.s_name, CASE WHEN s.s_id = e.e_shop THEN 'Y' ELSE 'N' END AS home_yn,
           CASE WHEN s.s_latitude IS NOT NULL OR ISNULL(s.s_wifi_ips, '') <> '' THEN 'Y' ELSE 'N' END AS location_yn
    FROM dbo.Employees e
    JOIN dbo.Shops s ON s.s_id = e.e_shop OR s.s_id IN (SELECT es.es_shop FROM dbo.EmployeeShops es WHERE es.es_employee = e.e_id)
    WHERE e.e_id = @employee AND ISNULL(s.s_active_yn, 'Y') = 'Y'
);
GO

-- ─── My attendance & pay. Sets: 1 profile/today, 2 month pay, 3 last payout, 4 attendance, 5 advances, 6 purchases, 7 payslips ───
CREATE OR ALTER PROCEDURE dbo.getMyStaffHome
    @username NVARCHAR(100),
    @month    VARCHAR(7) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @now DATETIME = dbo.GetGulfTime();
    DECLARE @today DATE = CAST(@now AS DATE);
    DECLARE @start DATE = ISNULL(TRY_CAST(NULLIF(@month, '') + '-01' AS DATE), DATEFROMPARTS(YEAR(@today), MONTH(@today), 1));
    DECLARE @emp INT = (SELECT TOP 1 e.e_id FROM dbo.Employees e JOIN dbo.Users u ON u.u_id = e.e_user
                        WHERE u.u_username = @username ORDER BY CASE WHEN e.e_active_yn = 'Y' THEN 0 ELSE 1 END, e.e_id DESC);

    -- 1 profile + today
    SELECT CASE WHEN @emp IS NULL THEN 'N' ELSE 'Y' END AS linked_yn,
           e.e_id, e.e_code, e.e_name, md.md_name AS designation, e.e_shop, s.s_name AS shop_name,
           e.e_pay_type, CAST(ISNULL(e.e_salary, 0) AS DECIMAL(18,2)) AS rate,
           CONVERT(CHAR(10), @today, 120) AS today, CONVERT(CHAR(5), @now, 108) AS now_time,
           FORMAT(@start, 'yyyy-MM') AS month,
           dbo.fn_isStaffSupervisor(@username) AS supervisor_yn,
           CASE WHEN s.s_latitude IS NOT NULL OR ISNULL(s.s_wifi_ips, '') <> '' THEN 'Y' ELSE 'N' END AS shop_location_yn,
           ISNULL(s.s_geofence_m, 100) AS geofence_m,
           t.a_id AS today_id, CONVERT(CHAR(5), t.a_start_time, 108) AS today_start, CONVERT(CHAR(5), t.a_end_time, 108) AS today_end,
           t.a_hours AS today_hours, t.a_start_method AS today_method, ts.s_name AS today_shop_name,
           (SELECT COUNT(*) FROM dbo.fn_employeeShops(@emp)) AS shop_count
    FROM (SELECT 1 AS x) d
    LEFT JOIN dbo.Employees e ON e.e_id = @emp
    LEFT JOIN dbo.MasterData md ON md.md_id = e.e_designation
    LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
    LEFT JOIN dbo.Attendance t ON t.a_employee = @emp AND t.a_date = @today
    LEFT JOIN dbo.Shops ts ON ts.s_id = ISNULL(t.a_shop, e.e_shop);

    -- 2 the month's pay (frozen when released)
    SELECT FORMAT(@start, 'yyyy-MM') AS month, ISNULL(r.sr_days, x.days) AS days, ISNULL(r.sr_hours, x.hours) AS hours,
           x.open_days, ISNULL(r.sr_gross, x.gross) AS gross, ISNULL(r.sr_advances, x.advances) AS advances,
           ISNULL(r.sr_purchases, x.purchases) AS purchases,
           ISNULL(r.sr_net, CAST(x.gross - x.advances - x.purchases AS DECIMAL(18,2))) AS net,
           r.sr_id AS release_id, CONVERT(CHAR(10), r.sr_paid_date, 120) AS paid_date
    FROM dbo.fn_salarySheet(@start, 0, ISNULL(@emp, -1)) x
    LEFT JOIN dbo.SalaryReleases r ON r.sr_employee = x.e_id AND r.sr_month = @start;

    -- 3 last payout
    SELECT TOP 1 r.sr_id, CONVERT(CHAR(7), r.sr_month, 120) AS month, r.sr_net AS net, r.sr_gross AS gross,
           r.sr_paid_mode AS paid_mode, CONVERT(CHAR(10), r.sr_paid_date, 120) AS paid_date
    FROM dbo.SalaryReleases r WHERE r.sr_employee = @emp ORDER BY r.sr_month DESC;

    -- 4 attendance of the month
    SELECT a.a_id, CONVERT(CHAR(10), a.a_date, 120) AS a_date, CONVERT(CHAR(5), a.a_start_time, 108) AS a_start_time,
           CONVERT(CHAR(5), a.a_end_time, 108) AS a_end_time, a.a_hours, a.a_remarks,
           ISNULL(a.a_start_method, 'Supervisor') AS a_start_method, a.a_self_yn, ws.s_name AS a_shop_name, a.a_corrected_yn,
           CONVERT(CHAR(5), a.a_orig_start, 108) AS a_orig_start, CONVERT(CHAR(5), a.a_orig_end, 108) AS a_orig_end
    FROM dbo.Attendance a
    LEFT JOIN dbo.Employees we ON we.e_id = a.a_employee
    LEFT JOIN dbo.Shops ws ON ws.s_id = ISNULL(a.a_shop, we.e_shop)
    WHERE a.a_employee = @emp AND a.a_date BETWEEN @start AND EOMONTH(@start)
    ORDER BY a.a_date DESC;

    -- 5 advances of the month
    SELECT sa_id, CONVERT(CHAR(10), sa_date, 120) AS sa_date, sa_amount, sa_payment_mode, sa_remarks
    FROM dbo.SalaryAdvances WHERE sa_employee = @emp AND sa_month = @start ORDER BY sa_date DESC;

    -- 6 staff purchases of the month
    SELECT stp_id, CONVERT(CHAR(10), stp_date, 120) AS stp_date, stp_bill_no, stp_bill_id, stp_amount, stp_remarks
    FROM dbo.StaffPurchases WHERE stp_employee = @emp AND stp_month = @start ORDER BY stp_date DESC;

    -- 7 payslips (last 12)
    SELECT TOP 12 r.sr_id, CONVERT(CHAR(7), r.sr_month, 120) AS month, FORMAT(r.sr_month, 'MMMM yyyy') AS month_name,
           r.sr_gross AS gross, r.sr_advances AS advances, r.sr_purchases AS purchases, r.sr_net AS net,
           r.sr_paid_mode AS paid_mode, CONVERT(CHAR(10), r.sr_paid_date, 120) AS paid_date
    FROM dbo.SalaryReleases r WHERE r.sr_employee = @emp ORDER BY r.sr_month DESC;

    -- 8 shops I may start at (home first)
    SELECT s_id, s_name, home_yn, location_yn FROM dbo.fn_employeeShops(ISNULL(@emp, -1)) ORDER BY home_yn DESC, s_name;
END
GO

-- ─── Is the device inside the shop? Returns method ('Wi-Fi' / 'GPS' / NULL) and the GPS distance in metres ───
CREATE OR ALTER PROCEDURE dbo.checkInsideShop
    @shop     INT,
    @lat      DECIMAL(9,6),
    @lng      DECIMAL(9,6),
    @accuracy INT,
    @ip       VARCHAR(45),
    @method   VARCHAR(12) OUTPUT,
    @distance INT OUTPUT,
    @message  NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @slat DECIMAL(9,6), @slng DECIMAL(9,6), @radius INT, @ips NVARCHAR(200);
    SELECT @slat = s_latitude, @slng = s_longitude, @radius = ISNULL(s_geofence_m, 100), @ips = s_wifi_ips
    FROM dbo.Shops WHERE s_id = @shop;
    SET @method = NULL; SET @distance = NULL; SET @message = NULL;

    IF @slat IS NULL AND ISNULL(@ips, '') = ''
    BEGIN SET @message = N'Your shop location is not set up yet — ask your supervisor'; RETURN; END

    IF ISNULL(@ip, '') <> '' AND ISNULL(@ips, '') <> ''
       AND EXISTS (SELECT 1 FROM dbo.SplitString(REPLACE(REPLACE(REPLACE(@ips, CHAR(13), ','), CHAR(10), ','), CHAR(9), ','))
                   WHERE LTRIM(RTRIM(Item)) = @ip)
    BEGIN SET @method = 'Wi-Fi'; RETURN; END

    IF @slat IS NOT NULL AND @lat IS NOT NULL AND @lng IS NOT NULL
    BEGIN
        SET @distance = CAST(ROUND(geography::Point(@lat, @lng, 4326).STDistance(geography::Point(@slat, @slng, 4326)), 0) AS INT);
        IF ISNULL(@accuracy, 0) > 500
        BEGIN SET @message = N'Your phone location is not accurate enough — turn on GPS / precise location and try again'; RETURN; END
        IF @distance <= @radius + (CASE WHEN ISNULL(@accuracy, 0) > 50 THEN 50 ELSE ISNULL(@accuracy, 0) END)
        BEGIN SET @method = 'GPS'; RETURN; END
        SET @message = CONCAT(N'You are about ', CASE WHEN @distance >= 1000 THEN CONCAT(CAST(@distance / 1000.0 AS DECIMAL(10,1)), ' km')
                                                      ELSE CONCAT(@distance, ' m') END,
                              N' from the shop — you can start only inside the shop or on the shop Wi-Fi');
        RETURN;
    END

    SET @message = CASE WHEN @slat IS NULL THEN N'Connect to the shop Wi-Fi to start your day'
                        ELSE N'Allow location access (or connect to the shop Wi-Fi) to start your day' END;
END
GO

-- ─── Start my day (self check-in, only inside the shop) ───
CREATE OR ALTER PROCEDURE dbo.startMyAttendance
    @username NVARCHAR(100),
    @lat      DECIMAL(9,6) = NULL,
    @lng      DECIMAL(9,6) = NULL,
    @accuracy INT = NULL,
    @ip       VARCHAR(45) = '',
    @at_shop  INT = 0               -- shop chosen on the app (0 = home shop); must be one of fn_employeeShops
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @now DATETIME = dbo.GetGulfTime();
    DECLARE @today DATE = CAST(@now AS DATE), @time TIME(0) = CAST(@now AS TIME(0));
    DECLARE @uid INT, @emp INT, @shop INT, @start TIME, @end TIME;
    SELECT @uid = u_id FROM dbo.Users WHERE u_username = @username;
    SELECT TOP 1 @emp = e.e_id, @shop = e.e_shop FROM dbo.Employees e
    WHERE e.e_user = @uid AND e.e_active_yn = 'Y' ORDER BY e.e_id DESC;

    IF @emp IS NULL BEGIN SELECT 0 AS id, 'Your login is not linked to an active staff record — ask your supervisor' AS message; RETURN; END
    SELECT @start = a_start_time, @end = a_end_time FROM dbo.Attendance WHERE a_employee = @emp AND a_date = @today;
    IF @start IS NOT NULL AND @end IS NULL
    BEGIN SELECT 0 AS id, CONCAT('Your day already started at ', CONVERT(CHAR(5), @start, 108)) AS message; RETURN; END
    IF @start IS NOT NULL BEGIN SELECT 0 AS id, 'Today''s attendance is already finished' AS message; RETURN; END
    IF dbo.fn_salaryReleased(@emp, @today) = 'Y'
    BEGIN SELECT 0 AS id, 'This month''s salary is already released — ask your supervisor' AS message; RETURN; END
    IF ISNULL(@at_shop, 0) <> 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.fn_employeeShops(@emp) WHERE s_id = @at_shop)
        BEGIN SELECT 0 AS id, 'You are not set up to work at that shop — ask your supervisor' AS message; RETURN; END
        SET @shop = @at_shop;
    END

    DECLARE @method VARCHAR(12), @distance INT, @msg NVARCHAR(300);
    EXEC dbo.checkInsideShop @shop, @lat, @lng, @accuracy, @ip, @method OUTPUT, @distance OUTPUT, @msg OUTPUT;
    IF @method IS NULL BEGIN SELECT 0 AS id, @msg AS message; RETURN; END

    INSERT INTO dbo.Attendance (a_employee, a_date, a_start_time, a_cre_by, a_self_yn, a_start_method,
                                a_start_lat, a_start_lng, a_start_distance_m, a_start_ip, a_shop)
    VALUES (@emp, @today, @time, @uid, 'Y', @method, @lat, @lng, @distance, NULLIF(@ip, ''), @shop);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id,
           CONCAT('Day started at ', CONVERT(CHAR(5), @time, 108), ' · ', (SELECT s_name FROM dbo.Shops WHERE s_id = @shop),
                  CASE @method WHEN 'Wi-Fi' THEN ' (shop Wi-Fi)' ELSE ' (in shop)' END) AS message;
END
GO

-- ─── End my day (location recorded, not required) ───
CREATE OR ALTER PROCEDURE dbo.endMyAttendance
    @username NVARCHAR(100),
    @lat      DECIMAL(9,6) = NULL,
    @lng      DECIMAL(9,6) = NULL,
    @accuracy INT = NULL,
    @ip       VARCHAR(45) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @now DATETIME = dbo.GetGulfTime();
    DECLARE @today DATE = CAST(@now AS DATE), @time TIME(0) = CAST(@now AS TIME(0));
    DECLARE @emp INT, @shop INT, @id INT, @start TIME;
    SELECT TOP 1 @emp = e.e_id, @shop = e.e_shop FROM dbo.Employees e JOIN dbo.Users u ON u.u_id = e.e_user
    WHERE u.u_username = @username AND e.e_active_yn = 'Y' ORDER BY e.e_id DESC;

    IF @emp IS NULL BEGIN SELECT 0 AS id, 'Your login is not linked to an active staff record — ask your supervisor' AS message; RETURN; END
    SELECT @id = a_id, @start = a_start_time, @shop = ISNULL(a_shop, @shop) FROM dbo.Attendance WHERE a_employee = @emp AND a_date = @today AND a_end_time IS NULL;
    IF @id IS NULL BEGIN SELECT 0 AS id, 'You have not started today' AS message; RETURN; END
    IF @time <= @start BEGIN SELECT 0 AS id, 'End time must be after the start time — try again in a minute' AS message; RETURN; END

    DECLARE @method VARCHAR(12), @distance INT, @msg NVARCHAR(300);
    EXEC dbo.checkInsideShop @shop, @lat, @lng, @accuracy, @ip, @method OUTPUT, @distance OUTPUT, @msg OUTPUT;

    UPDATE dbo.Attendance
    SET a_end_time = @time, a_end_method = ISNULL(@method, 'Outside'), a_end_lat = @lat, a_end_lng = @lng
    WHERE a_id = @id;
    SELECT @id AS id, CONCAT('Day ended at ', CONVERT(CHAR(5), @time, 108)) AS message;
END
GO

-- ─── Attendance Manager: Option "AttendanceManager" under HR (Menu Allocation > Option) ───
-- Can see and fix every staff member's attendance (start / end times) without the salary rights of StaffSupervisor.
DECLARE @hrMenu INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'HR' AND m_parrent = 0 AND m_type = 'Menu');
IF @hrMenu IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_type = 'Option' AND m_link = 'AttendanceManager')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Attendance Manager', 'AttendanceManager', 'fa-clock-o', @hrMenu, 'Option', 1, dbo.GetGulfTime());
DECLARE @opt INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_type = 'Option' AND m_link = 'AttendanceManager');
IF @opt IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @opt)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @opt, 1, dbo.GetGulfTime());
GO

-- 'Y' when @username may see / fix everyone's attendance: admin, StaffSupervisor or AttendanceManager.
CREATE OR ALTER FUNCTION dbo.fn_canManageAttendance (@username NVARCHAR(100))
RETURNS CHAR(1)
AS
BEGIN
    IF dbo.fn_isStaffSupervisor(@username) = 'Y' RETURN 'Y';
    DECLARE @id INT = (SELECT u_id FROM dbo.Users WHERE u_username = @username AND ISNULL(u_active_yn, 'Y') = 'Y');
    IF @id IS NULL RETURN 'N';
    RETURN dbo.fn_hasOption(@id, 'AttendanceManager');
END
GO

-- ─── Attendance board (ERP Attendance page, HR Dashboard, app): 1 every active staff member on @date,
--     2 earlier days without an end time (last 62 days), 3 corrections made in the last 7 days ───
CREATE OR ALTER PROCEDURE dbo.getAttendanceBoard
    @date DATE = NULL,
    @shop INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET @date = ISNULL(@date, CAST(dbo.GetGulfTime() AS DATE));

    SELECT e.e_id, e.e_code, e.e_name, ISNULL(a.a_shop, e.e_shop) AS e_shop, s.s_name AS shop_name, hs.s_name AS home_shop_name, e.e_pay_type,
           a.a_id, CONVERT(CHAR(5), a.a_start_time, 108) AS a_start_time, CONVERT(CHAR(5), a.a_end_time, 108) AS a_end_time,
           a.a_hours, ISNULL(a.a_start_method, CASE WHEN a.a_id IS NULL THEN NULL ELSE 'Supervisor' END) AS a_start_method,
           a.a_start_distance_m, a.a_self_yn, a.a_corrected_yn, a.a_remarks,
           CONVERT(CHAR(5), a.a_orig_start, 108) AS a_orig_start, CONVERT(CHAR(5), a.a_orig_end, 108) AS a_orig_end,
           CASE WHEN a.a_id IS NULL THEN 'Not started' WHEN a.a_end_time IS NULL THEN 'Working' ELSE 'Finished' END AS status
    FROM dbo.Employees e
    LEFT JOIN dbo.Attendance a ON a.a_employee = e.e_id AND a.a_date = @date
    LEFT JOIN dbo.Shops s ON s.s_id = ISNULL(a.a_shop, e.e_shop)
    LEFT JOIN dbo.Shops hs ON hs.s_id = e.e_shop
    WHERE e.e_active_yn = 'Y' AND (@shop = 0 OR ISNULL(a.a_shop, e.e_shop) = @shop)
      AND (e.e_join_date IS NULL OR e.e_join_date <= @date)
    ORDER BY CASE WHEN a.a_id IS NULL THEN 1 ELSE 0 END, a.a_start_time, e.e_name;

    SELECT a.a_id, CONVERT(CHAR(10), a.a_date, 120) AS a_date, a.a_employee, e.e_code, e.e_name, s.s_name AS shop_name,
           CONVERT(CHAR(5), a.a_start_time, 108) AS a_start_time, ISNULL(a.a_start_method, 'Supervisor') AS a_start_method
    FROM dbo.Attendance a
    JOIN dbo.Employees e ON e.e_id = a.a_employee
    LEFT JOIN dbo.Shops s ON s.s_id = ISNULL(a.a_shop, e.e_shop)
    WHERE a.a_end_time IS NULL AND a.a_date < @date AND a.a_date >= DATEADD(DAY, -62, @date)
      AND (@shop = 0 OR ISNULL(a.a_shop, e.e_shop) = @shop)
    ORDER BY a.a_date DESC, e.e_name;

    SELECT a.a_id, CONVERT(CHAR(10), a.a_date, 120) AS a_date, e.e_name,
           CONVERT(CHAR(5), a.a_orig_start, 108) AS a_orig_start, CONVERT(CHAR(5), a.a_orig_end, 108) AS a_orig_end,
           CONVERT(CHAR(5), a.a_start_time, 108) AS a_start_time, CONVERT(CHAR(5), a.a_end_time, 108) AS a_end_time,
           ISNULL(a.a_start_method, 'Supervisor') AS a_start_method, u.u_name AS corrected_by,
           CONVERT(CHAR(16), a.a_upd_date, 120) AS corrected_on, a.a_remarks
    FROM dbo.Attendance a
    JOIN dbo.Employees e ON e.e_id = a.a_employee
    LEFT JOIN dbo.Users u ON u.u_id = a.a_upd_by
    WHERE a.a_corrected_yn = 'Y' AND a.a_upd_date >= DATEADD(DAY, -7, dbo.GetGulfTime())
      AND (@shop = 0 OR ISNULL(a.a_shop, e.e_shop) = @shop)
    ORDER BY a.a_upd_date DESC;
END
GO
