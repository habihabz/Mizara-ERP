/*
    One-off cleanup of a Mizara-ERP database restored from the TCOMP ERP backup.
    Keeps only the objects used by the Mizara code base and drops all laptop / Noon objects.
    Safe to re-run. Take a backup first.

    Keep-lists below must match the code: if you add a table/SP/function that should survive
    a re-run of this script, add it here.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @keepTables TABLE (n sysname PRIMARY KEY);
INSERT @keepTables VALUES
 ('Users'),('roles'),('Menus'),('RoleMenu'),('PasswordResetCodes'),
 ('Make'),('MasterData'),('Suppliers'),('Customers'),('Shops'),('CountryCodes'),('Employees'),
 ('Constants'),('ErrorLogs'),
 ('TableDetails'),('TableRemarks'),('AiRules'),('Chats');

DECLARE @keepRoutines TABLE (n sysname PRIMARY KEY);
INSERT @keepRoutines VALUES
 -- functions
 ('GetGulfTime'),('fn_hasOption'),('SplitString'),('fn_checkOptionAllocatedByValue'),('CalculateVat'),
 -- auth / users / roles / menus
 ('getlogin'),('getUser'),('getUsers'),('getUserByUsername'),('createOrUpdateUser'),('deleteUser'),('updateUserPassword'),
 ('resetPassword'),('sendPasswordResetCode'),('verifyPasswordResetCode'),('sendUsernameReminder'),
 ('getRole'),('getRoles'),('createOrUpdateRole'),('deleteRole'),
 ('getMenu'),('getMenus'),('getMenuTypes'),('getMenusByType'),('getMenusByRoleAndType'),('getMenuItemByRoleAndParrent'),
 ('createOrUpdateMenu'),('deleteMenu'),('createOrUpdateRoleMenu'),('checkOptionAllocatedByValue'),
 -- masters
 ('getMake'),('getMakes'),('createOrUpdateMake'),('deleteMake'),
 ('getMasterData'),('getMasterDatas'),('getMasterDataTypes'),('getMasterDatasByType'),('createOrUpdateMasterData'),('deleteMasterData'),
 ('getSupplier'),('getSuppliers'),('createOrUpdateSupplier'),('deleteSupplier'),
 ('getCustomer'),('getCustomers'),('createOrUpdateCustomer'),('deleteCustomer'),
 ('getShop'),('getShops'),('createOrUpdateShop'),('deleteShop'),
 ('getCountryCode'),('getCountryCodes'),('createOrUpdateCountryCode'),('deleteCountryCode'),
 -- config & logs
 ('getConstant'),('getConstants'),('getConstantByKey'),('createOrUpdateConstant'),('deleteConstant'),('updateConstantValue'),
 ('getErrorLogs'),('createOrUpdateErrorLog'),('deleteErrorLog'),
 -- AI assistant
 ('getAiRule'),('getAiRules'),('createOrUpdateAiRule'),('deleteAiRule'),
 ('getChat'),('getChats'),('getChatsBySession'),('createOrUpdateChat'),('deleteChat'),
 ('getMySavedChats'),('getMyMostUsedPrompts'),('savePrompt'),('clearSavedPrompt'),('reportPrompt'),
 ('getProcedure'),('getProcedures'),('getTableInformations'),('getTableDetails'),('insertTableDetails'),
 ('getTableRemark'),('getTableRemarks'),('updateTableRemark'),('updateColumnRemarks'),
 -- added by create_table_detail_and_error_log_procs.sql
 ('getTableDetail'),('createOrUpdateTableDetail'),('deleteTableDetail'),('getErrorLog'),
 ('getEmployees'),('getEmployee'),('createOrUpdateEmployee'),('deleteEmployee');

DECLARE @sql nvarchar(max) = N'';

BEGIN TRAN;

-- 1. Foreign keys on tables being dropped
SELECT @sql += N'ALTER TABLE ' + QUOTENAME(SCHEMA_NAME(t.schema_id)) + '.' + QUOTENAME(t.name)
             + N' DROP CONSTRAINT ' + QUOTENAME(fk.name) + N';' + CHAR(10)
FROM sys.foreign_keys fk
JOIN sys.tables t ON t.object_id = fk.parent_object_id
WHERE t.name NOT IN (SELECT n FROM @keepTables)
   OR OBJECT_NAME(fk.referenced_object_id) NOT IN (SELECT n FROM @keepTables);

-- 2. Views (none are used)
SELECT @sql += N'DROP VIEW ' + QUOTENAME(SCHEMA_NAME(schema_id)) + '.' + QUOTENAME(name) + N';' + CHAR(10)
FROM sys.views WHERE is_ms_shipped = 0;

-- 3. Procedures
SELECT @sql += N'DROP PROCEDURE ' + QUOTENAME(SCHEMA_NAME(schema_id)) + '.' + QUOTENAME(name) + N';' + CHAR(10)
FROM sys.procedures
WHERE is_ms_shipped = 0 AND name NOT IN (SELECT n FROM @keepRoutines);

-- 4. Functions
SELECT @sql += N'DROP FUNCTION ' + QUOTENAME(SCHEMA_NAME(schema_id)) + '.' + QUOTENAME(name) + N';' + CHAR(10)
FROM sys.objects
WHERE type IN ('FN','IF','TF') AND is_ms_shipped = 0 AND name NOT IN (SELECT n FROM @keepRoutines);

-- 5. Tables
SELECT @sql += N'DROP TABLE ' + QUOTENAME(SCHEMA_NAME(schema_id)) + '.' + QUOTENAME(name) + N';' + CHAR(10)
FROM sys.tables
WHERE is_ms_shipped = 0 AND name NOT IN (SELECT n FROM @keepTables);

EXEC sys.sp_executesql @sql;

-- 6. Menus for pages that no longer exist (RoleMenu rows first)
DECLARE @keepMenus TABLE (id int PRIMARY KEY);
INSERT @keepMenus VALUES
 (1),   -- Masters
 (74),  -- AI
 (138), -- Config
 (4),(5),(9),(10),(11),(14),(15),(16),(27),(69), -- users, roles, menus, menu allocation, make, master data, customers, suppliers, shops, country codes
 (75),(76),                                     -- table details, ai rules
 (141),(34);                                    -- constants, error logs

DELETE FROM RoleMenu WHERE rm_menu NOT IN (SELECT id FROM @keepMenus);
DELETE FROM Menus    WHERE m_id    NOT IN (SELECT id FROM @keepMenus);

UPDATE Menus SET m_parrent = 138 WHERE m_id = 34;          -- Error Logs: Reports -> Config
UPDATE Menus SET m_type = 'MenuItem' WHERE m_id = 14;      -- fix 'MenuITem' typo

-- 7. AI metadata about tables that no longer exist
DELETE FROM TableDetails WHERE td_table_name NOT IN (SELECT n FROM @keepTables);
DELETE FROM TableRemarks WHERE tr_table_name NOT IN (SELECT n FROM @keepTables);

-- 8. Master data types that only applied to laptops / Noon
DELETE FROM MasterData WHERE md_type IN
 ('AdapterSize','AdapterType','Grade','HardDiskSize','HardDiskType','KeyboardLanguage','Plateform',
  'Processor','ProcessorGeneration','ProductionStatus','RamSize','RamType','SalesCategory','SpecChangeFrom',
  'WarrantyAmount','WarrantyDuration','WarrantyType','InvoiceStatus');

-- 9. AI rules describing laptop / Noon tables: deactivated (not deleted) so they can be reviewed in AI Rules
UPDATE AiRules SET ar_active_yn = 'N' WHERE ar_id IN (1,6,7,10,11,12,13,14,16,17,18,19,23);

COMMIT;

-- Summary
SELECT type_desc, COUNT(*) AS cnt FROM sys.objects WHERE is_ms_shipped = 0 GROUP BY type_desc ORDER BY cnt DESC;
GO

/* ---------------------------------------------------------------------------
   10. Laptop-only columns: drop them and align the SPs with the API
       (Suppliers.s_gen_serial_yn, Shops.s_box_allocation_yn, CountryCodes.cc_noon_*)
   --------------------------------------------------------------------------- */
DECLARE @sql nvarchar(max) = N'';
SELECT @sql += N'ALTER TABLE dbo.' + QUOTENAME(OBJECT_NAME(c.object_id)) + N' DROP CONSTRAINT ' + QUOTENAME(dc.name) + N';' + CHAR(10)
FROM sys.columns c JOIN sys.default_constraints dc ON dc.object_id = c.default_object_id
WHERE (OBJECT_NAME(c.object_id) = 'Suppliers'    AND c.name = 's_gen_serial_yn')
   OR (OBJECT_NAME(c.object_id) = 'Shops'        AND c.name = 's_box_allocation_yn')
   OR (OBJECT_NAME(c.object_id) = 'CountryCodes' AND c.name IN ('cc_noon_code','cc_noon_fbn_fee'));
EXEC sys.sp_executesql @sql;

IF COL_LENGTH('dbo.Suppliers','s_gen_serial_yn')       IS NOT NULL ALTER TABLE dbo.Suppliers    DROP COLUMN s_gen_serial_yn;
IF COL_LENGTH('dbo.Shops','s_box_allocation_yn')       IS NOT NULL ALTER TABLE dbo.Shops        DROP COLUMN s_box_allocation_yn;
IF COL_LENGTH('dbo.CountryCodes','cc_noon_code')       IS NOT NULL ALTER TABLE dbo.CountryCodes DROP COLUMN cc_noon_code;
IF COL_LENGTH('dbo.CountryCodes','cc_noon_fbn_fee')    IS NOT NULL ALTER TABLE dbo.CountryCodes DROP COLUMN cc_noon_fbn_fee;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateSupplier
    @s_id INT, @s_name VARCHAR(50), @s_active_yn VARCHAR(1), @s_cre_by INT, @s_tax_type VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM Suppliers WHERE s_id = @s_id)
    BEGIN
        UPDATE Suppliers
        SET s_name = @s_name, s_active_yn = @s_active_yn, s_tax_type = @s_tax_type,
            s_cre_by = @s_cre_by, s_cre_date = dbo.GetGulfTime()
        WHERE s_id = @s_id;
        SELECT @s_id AS id, 'Success' AS message;
    END
    ELSE IF EXISTS (SELECT 1 FROM Suppliers WHERE s_name = @s_name)
        SELECT 0 AS id, 'Already Exists' AS message;
    ELSE
    BEGIN
        INSERT INTO Suppliers (s_name, s_active_yn, s_cre_by, s_cre_date, s_tax_type)
        VALUES (@s_name, @s_active_yn, @s_cre_by, dbo.GetGulfTime(), @s_tax_type);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateShop
    @s_id INT, @s_name NVARCHAR(100), @s_active_yn CHAR(1), @s_cre_by INT
AS
BEGIN
    SET NOCOUNT ON;
    IF @s_id = 0
    BEGIN
        INSERT INTO Shops (s_name, s_active_yn, s_cre_by, s_cre_date)
        VALUES (@s_name, @s_active_yn, @s_cre_by, dbo.GetGulfTime());
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        UPDATE Shops SET s_name = @s_name, s_active_yn = @s_active_yn WHERE s_id = @s_id;
        SELECT @s_id AS id, 'Success' AS message;
    END
END;
GO
