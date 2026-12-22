/* =====================================================================================================
   ERP clock = India time (IST, UTC+5:30). The shops are in India; the ERP template used Gulf time (UTC+4).
   dbo.GetGulfTime() keeps its name (it is used by every SP, default and script) but now returns India time;
   dbo.GetIndiaTime() is the same clock under its real name for new code. Both work from GETUTCDATE(), so they
   are right whatever time zone the SQL Server machine is set to.
   One-time data fix (marked by Constants key CLOCK_INDIA_FIXED, so re-running does nothing): attendance times
   stamped by the server (self check-in by GPS / Wi-Fi) before the switch were in Gulf time: + 90 minutes.
   Times typed by a supervisor were already India time and are not changed. Safe to re-run.
   ===================================================================================================== */
SET NOCOUNT ON;
GO

CREATE OR ALTER FUNCTION dbo.GetIndiaTime()
RETURNS DATETIME
AS
BEGIN
    RETURN DATEADD(MINUTE, 330, GETUTCDATE());
END;
GO

/* Legacy name kept: returns India time (see above). Column defaults that call it block ALTER FUNCTION, so they are
   dropped, the function is changed and the same defaults are put back, all in one transaction. */
IF OBJECT_DEFINITION(OBJECT_ID('dbo.GetGulfTime')) NOT LIKE '%330%'
BEGIN
    SET XACT_ABORT ON;
    DECLARE @defs TABLE (tbl NVARCHAR(300), col SYSNAME, name SYSNAME, def NVARCHAR(MAX));
    INSERT INTO @defs
    SELECT QUOTENAME(SCHEMA_NAME(t.schema_id)) + '.' + QUOTENAME(t.name), c.name, dc.name, dc.definition
    FROM sys.default_constraints dc
    JOIN sys.tables t ON t.object_id = dc.parent_object_id
    JOIN sys.columns c ON c.object_id = dc.parent_object_id AND c.column_id = dc.parent_column_id
    WHERE dc.definition LIKE '%GetGulfTime%';
    DECLARE @sql NVARCHAR(MAX) = N'';
    BEGIN TRAN;
    SELECT @sql += N'ALTER TABLE ' + tbl + N' DROP CONSTRAINT ' + QUOTENAME(name) + N';' FROM @defs;
    EXEC sp_executesql @sql;
    EXEC (N'ALTER FUNCTION dbo.GetGulfTime()
RETURNS DATETIME
AS
BEGIN
    RETURN DATEADD(MINUTE, 330, GETUTCDATE());
END;');
    SET @sql = N'';
    SELECT @sql += N'ALTER TABLE ' + tbl + N' ADD CONSTRAINT ' + QUOTENAME(name) + N' DEFAULT ' + def + N' FOR ' + QUOTENAME(col) + N';' FROM @defs;
    EXEC sp_executesql @sql;
    COMMIT;
    DECLARE @n INT = (SELECT COUNT(*) FROM @defs);
    PRINT CONCAT('dbo.GetGulfTime now returns India time; column defaults put back: ', @n);
END
ELSE
    PRINT 'dbo.GetGulfTime already returns India time.';
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = 'CLOCK_INDIA_FIXED')
BEGIN
    BEGIN TRAN;
    IF OBJECT_ID('dbo.Attendance', 'U') IS NOT NULL
    BEGIN
        UPDATE dbo.Attendance SET a_start_time = DATEADD(MINUTE, 90, a_start_time)
        WHERE a_start_time IS NOT NULL AND a_start_method IN ('GPS', 'Wi-Fi') AND a_start_time < '22:30';
        PRINT CONCAT('Attendance start times moved to India time: ', @@ROWCOUNT);
        UPDATE dbo.Attendance SET a_end_time = DATEADD(MINUTE, 90, a_end_time)
        WHERE a_end_time IS NOT NULL AND a_end_method IN ('GPS', 'Wi-Fi') AND a_end_time < '22:30';
        PRINT CONCAT('Attendance end times moved to India time: ', @@ROWCOUNT);
    END;
    INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
    VALUES ('CLOCK_INDIA_FIXED', 'ERP clock switched to India time', 'Text', CONVERT(VARCHAR(19), dbo.GetIndiaTime(), 120),
            'Set by db/set_india_time.sql: server-stamped attendance times moved from Gulf to India time once. Do not delete.', 1, dbo.GetIndiaTime());
    COMMIT;
END
ELSE
    PRINT 'Attendance times were already moved to India time.';
GO

SELECT dbo.GetIndiaTime() AS india_now, dbo.GetGulfTime() AS erp_now, GETUTCDATE() AS utc_now;
GO
