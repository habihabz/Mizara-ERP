IF OBJECT_ID('dbo.SalesDeleteHistory', 'U') IS NULL
BEGIN
    CREATE TABLE [dbo].[SalesDeleteHistory](
        [sdh_id] [int] IDENTITY(1,1) NOT NULL,
        [sdh_sale_type] [varchar](20) NOT NULL,
        [sdh_delete_type] [varchar](20) NULL,
        [sdh_ref_id] [int] NOT NULL,
        [sdh_so_id] [int] NULL,
        [sdh_serial_no] [nvarchar](255) NULL,
        [sdh_invoice_no] [varchar](255) NULL,
        [sdh_item_nr] [varchar](255) NULL,
        [sdh_invoice_date] [date] NULL,
        [sdh_customer] [nvarchar](255) NULL,
        [sdh_price] [decimal](18, 2) NULL,
        [sdh_mh_id] [int] NULL,
        [sdh_stock_updated_yn] [char](1) NULL,
        [sdh_data] [nvarchar](max) NULL,
        [sdh_reason] [nvarchar](500) NULL,
        [sdh_cre_by] [int] NULL,
        [sdh_cre_date] [datetime] NULL,
     CONSTRAINT [PK_SalesDeleteHistory] PRIMARY KEY CLUSTERED ([sdh_id] ASC)
    )
END
GO

IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_delete_type') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_delete_type] [varchar](20) NULL;
GO

IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_data') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_data] [nvarchar](max) NULL;
GO

IF OBJECT_ID('dbo.ReturnDeleteHistory', 'U') IS NULL
BEGIN
    CREATE TABLE [dbo].[ReturnDeleteHistory](
        [rdh_id] [int] IDENTITY(1,1) NOT NULL,
        [rdh_return_type] [varchar](30) NOT NULL,
        [rdh_sr_id] [int] NULL,
        [rdh_so_id] [int] NULL,
        [rdh_serial_no] [nvarchar](255) NULL,
        [rdh_nc_id] [int] NULL,
        [rdh_invoice_no] [varchar](255) NULL,
        [rdh_item_nr] [varchar](255) NULL,
        [rdh_amount] [decimal](18, 2) NULL,
        [rdh_mh_id] [int] NULL,
        [rdh_stock_updated_yn] [char](1) NULL,
        [rdh_data] [nvarchar](max) NULL,
        [rdh_reason] [nvarchar](500) NULL,
        [rdh_cre_by] [int] NULL,
        [rdh_cre_date] [datetime] NULL,
     CONSTRAINT [PK_ReturnDeleteHistory] PRIMARY KEY CLUSTERED ([rdh_id] ASC)
    )
END
GO

IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_adapter_id') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_adapter_id] [int] NULL;
GO

IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_amdh_id') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_amdh_id] [int] NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_adapter_id') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_adapter_id] [int] NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_amdh_id') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_amdh_id] [int] NULL;
GO

-- columns that came from the old DELETE_SALES_COMPLETE.sql
IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_sold_by') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_sold_by] [int] NULL;
GO

IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_sold_date') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_sold_date] [datetime] NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_nr_id') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_nr_id] [int] NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_replacement_serial') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_replacement_serial] [nvarchar](255) NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_customer') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_customer] [nvarchar](255) NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_returned_by') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_returned_by] [int] NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_returned_date') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_returned_date] [datetime] NULL;
GO

IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('dbo.ReturnDeleteHistory') AND name = 'rdh_sr_id' AND is_nullable = 0)
    ALTER TABLE [dbo].[ReturnDeleteHistory] ALTER COLUMN [rdh_sr_id] [int] NULL;
GO

IF COL_LENGTH('dbo.SalesDeleteHistory', 'sdh_recovered_yn') IS NULL
    ALTER TABLE [dbo].[SalesDeleteHistory] ADD [sdh_recovered_yn] [char](1) NULL, [sdh_recovered_by] [int] NULL,
        [sdh_recovered_date] [datetime] NULL, [sdh_recover_reason] [nvarchar](500) NULL;
GO

IF COL_LENGTH('dbo.ReturnDeleteHistory', 'rdh_recovered_yn') IS NULL
    ALTER TABLE [dbo].[ReturnDeleteHistory] ADD [rdh_recovered_yn] [char](1) NULL, [rdh_recovered_by] [int] NULL,
        [rdh_recovered_date] [datetime] NULL, [rdh_recover_reason] [nvarchar](500) NULL;
GO

IF COL_LENGTH('dbo.AdapterMovementDeleteHistory', 'amdh_recovered_yn') IS NULL
    ALTER TABLE [dbo].[AdapterMovementDeleteHistory] ADD [amdh_recovered_yn] [char](1) NULL, [amdh_recovered_by] [int] NULL,
        [amdh_recovered_date] [datetime] NULL;
GO

IF OBJECT_ID('dbo.AdapterMovementDeleteHistory', 'U') IS NULL
BEGIN
    CREATE TABLE [dbo].[AdapterMovementDeleteHistory](
        [amdh_id] [int] IDENTITY(1,1) NOT NULL,
        [amdh_history_type] [varchar](20) NOT NULL,
        [amdh_history_id] [int] NOT NULL,
        [amdh_am_id] [int] NOT NULL,
        [amdh_adapter] [int] NULL,
        [amdh_qty] [int] NULL,
        [amdh_serial_no] [nvarchar](100) NULL,
        [amdh_stock_before] [int] NULL,
        [amdh_stock_after] [int] NULL,
        [amdh_data] [nvarchar](max) NULL,
        [amdh_cre_by] [int] NULL,
        [amdh_cre_date] [datetime] NULL,
     CONSTRAINT [PK_AdapterMovementDeleteHistory] PRIMARY KEY CLUSTERED ([amdh_id] ASC)
    )
END
GO

IF NOT EXISTS (SELECT 1 FROM status WHERE s_name = 'Sale Deleted')
    INSERT INTO status (s_name, s_type, s_cre_by, s_cre_date)
    SELECT 'Sale Deleted', s_type, s_cre_by, dbo.GetGulfTime() FROM status WHERE s_id = 4;
GO

IF NOT EXISTS (SELECT 1 FROM status WHERE s_name = 'Return Deleted')
    INSERT INTO status (s_name, s_type, s_cre_by, s_cre_date)
    SELECT 'Return Deleted', s_type, s_cre_by, dbo.GetGulfTime() FROM status WHERE s_id = 5;
GO

CREATE OR ALTER FUNCTION dbo.fn_getMovementId (@serial_no nvarchar(255), @status int, @from datetime)
RETURNS int
AS
BEGIN
    RETURN (
        SELECT TOP 1 mh_id
        FROM MovementHistory
        WHERE mh_serial_no = @serial_no
          AND mh_status = @status
          AND mh_cre_date >= DATEADD(MINUTE, -1, @from)
        ORDER BY mh_id
    );
END
GO

CREATE OR ALTER FUNCTION dbo.fn_isLatestMovement (@serial_no nvarchar(255), @mh_id int)
RETURNS char(1)
AS
BEGIN
    IF @mh_id IS NULL
        RETURN 'N';

    IF EXISTS (
        SELECT 1 FROM MovementHistory
        WHERE mh_serial_no = @serial_no AND mh_id > @mh_id AND mh_status IN (4, 5, 24)
    )
        RETURN 'N';

    RETURN 'Y';
END
GO

CREATE OR ALTER FUNCTION dbo.fn_getNextMovementText (@serial_no nvarchar(255), @mh_id int)
RETURNS varchar(100)
AS
BEGIN
    DECLARE @text varchar(100);

    IF @mh_id IS NULL
        RETURN NULL;

    SELECT TOP 1 @text =
        CASE mh_status WHEN 4 THEN 'sold again' WHEN 5 THEN 'returned' ELSE 'returned by credit note' END
        + ' on ' + FORMAT(mh_cre_date, 'dd-MMM-yyyy')
    FROM MovementHistory
    WHERE mh_serial_no = @serial_no AND mh_id > @mh_id AND mh_status IN (4, 5, 24)
    ORDER BY mh_id;

    RETURN @text;
END
GO

CREATE OR ALTER FUNCTION dbo.fn_hasOption (@user int, @value varchar(100))
RETURNS char(1)
AS
BEGIN
    IF EXISTS (SELECT 1 FROM dbo.fn_checkOptionAllocatedByValue(@user, @value))
        RETURN 'Y';

    IF @value = 'DeleteRecentSale' AND EXISTS (SELECT 1 FROM dbo.fn_checkOptionAllocatedByValue(@user, 'DeleteOldSale'))
        RETURN 'Y';

    IF @value = 'DeleteRecentReturn' AND EXISTS (SELECT 1 FROM dbo.fn_checkOptionAllocatedByValue(@user, 'DeleteOldReturn'))
        RETURN 'Y';

    RETURN 'N';
END
GO

CREATE OR ALTER PROC deleteAdapterMovementWithBackup
    @am_id int,
    @history_type varchar(20),
    @history_id int,
    @user int,
    @adapter_id int = NULL OUTPUT,
    @amdh_id int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @adapter int;

    SELECT @adapter = am_adapter FROM AdapterMovements WHERE am_id = @am_id;

    IF @adapter IS NULL
        RETURN;

    INSERT INTO AdapterMovementDeleteHistory
    (amdh_history_type, amdh_history_id, amdh_am_id, amdh_adapter, amdh_qty, amdh_serial_no,
     amdh_stock_before, amdh_data, amdh_cre_by, amdh_cre_date)
    SELECT
        @history_type, @history_id, am.am_id, am.am_adapter, am.am_qty, am.am_serial_no,
        a.a_current_stock,
        (SELECT * FROM AdapterMovements x WHERE x.am_id = @am_id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        @user, dbo.GetGulfTime()
    FROM AdapterMovements am
    LEFT JOIN Adapters a ON a.a_id = am.am_adapter
    WHERE am.am_id = @am_id;

    SET @amdh_id = SCOPE_IDENTITY();

    DELETE FROM AdapterMovements WHERE am_id = @am_id;

    UPDATE Adapters
    SET a_current_stock =
        ISNULL((SELECT SUM(asr_qty) FROM AdapterStockReceive WHERE asr_adapter = @adapter), 0) -
        ISNULL((SELECT SUM(am_qty) FROM AdapterMovements WHERE am_adapter = @adapter), 0)
    WHERE a_id = @adapter;

    UPDATE AdapterMovementDeleteHistory
    SET amdh_stock_after = (SELECT a_current_stock FROM Adapters WHERE a_id = @adapter)
    WHERE amdh_id = @amdh_id;

    SET @adapter_id = @adapter;
END
GO