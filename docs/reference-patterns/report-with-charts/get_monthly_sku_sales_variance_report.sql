CREATE OR ALTER PROC [dbo].[getMonthlySkuSalesVarianceReport]
    @rp_date_range VARCHAR(100) = '',
    @rp_country_code VARCHAR(50) = '',
    @rp_sku VARCHAR(MAX) = '',
    @rp_user INT = 0,
    @rp_flag VARCHAR(10) = 'false'
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @startDate DATE;
    DECLARE @endDate DATE;
    DECLARE @dynamicCols NVARCHAR(MAX) = '';

    IF @rp_date_range IS NOT NULL AND CHARINDEX(',', @rp_date_range) > 0
    BEGIN
        SET @startDate = CAST(SUBSTRING(@rp_date_range, 1, CHARINDEX(',', @rp_date_range) - 1) AS DATE);
        SET @endDate = CAST(SUBSTRING(@rp_date_range, CHARINDEX(',', @rp_date_range) + 1, LEN(@rp_date_range)) AS DATE);
    END;

    -- Date range is required: show only months in between From Month and To Month
    IF @startDate IS NULL OR @endDate IS NULL
    BEGIN
        SELECT CAST('' AS NVARCHAR(100)) AS [SKU] WHERE 1 = 0;
        RETURN;
    END;

    IF @startDate > @endDate
    BEGIN
        DECLARE @tempDate DATE = @startDate;
        SET @startDate = @endDate;
        SET @endDate = @tempDate;
    END;

    IF @rp_flag <> 'True'
    BEGIN
        SET @dynamicCols = '
            ISNULL(sk.[Make], '''') AS [Make],
            ISNULL(sk.[Model], '''') AS [Model],
            ISNULL(sk.[Processor], '''') AS [Processor],
            ISNULL(sk.[Hard Disk], '''') AS [Hard Disk],
            ISNULL(sk.[Ram], '''') AS [Ram],';
    END;

    SELECT 
        ns_sku,
        FORMAT(ns_invoice_date, 'yyyy-MM') AS YearMonth,
        CAST(
            COUNT(*) * 1.0 / DAY(EOMONTH(ns_invoice_date))
            AS DECIMAL(18,2)
        ) AS MonthlyAverage
    INTO #SalesData
    FROM NoonSales
    WHERE ns_invoice_date >= @startDate
        AND ns_invoice_date < DATEADD(DAY, 1, @endDate)
        AND (
            ISNULL(@rp_country_code, '') = '' 
            OR @rp_country_code = 'All' 
            OR @rp_country_code = '0'
            OR @rp_country_code = 'Both'
            OR UPPER(TRIM(ns_country_code)) = UPPER(TRIM(@rp_country_code))
            OR (UPPER(TRIM(@rp_country_code)) IN ('KSA', 'SA') AND UPPER(TRIM(ns_country_code)) IN ('KSA', 'SA'))
            OR (UPPER(TRIM(@rp_country_code)) IN ('AE', 'UAE') AND UPPER(TRIM(ns_country_code)) IN ('AE', 'UAE'))
            OR UPPER(TRIM(ns_country_code)) IN (SELECT UPPER(TRIM(value)) FROM STRING_SPLIT(@rp_country_code, ','))
        )
        AND (@rp_sku = '' OR ns_sku IN (
            SELECT TRIM(value)
            FROM STRING_SPLIT(@rp_sku, ',')
        ))
    GROUP BY
        ns_sku,
        FORMAT(ns_invoice_date, 'yyyy-MM'),
        DAY(EOMONTH(ns_invoice_date));

    -- Generate ONLY the calendar months strictly between @startDate and @endDate
    DECLARE @cols NVARCHAR(MAX);
    DECLARE @sql NVARCHAR(MAX);

    ;WITH MonthSequence AS (
        SELECT DATEFROMPARTS(YEAR(@startDate), MONTH(@startDate), 1) AS MonthDate
        UNION ALL
        SELECT DATEADD(MONTH, 1, MonthDate)
        FROM MonthSequence
        WHERE MonthDate < DATEFROMPARTS(YEAR(@endDate), MONTH(@endDate), 1)
    )
    SELECT @cols = STRING_AGG(QUOTENAME(FORMAT(MonthDate, 'yyyy-MM')), ',') WITHIN GROUP (ORDER BY MonthDate)
    FROM MonthSequence
    OPTION (MAXRECURSION 500);

    IF @cols IS NULL
    BEGIN
        SELECT CAST('' AS NVARCHAR(100)) AS [SKU] WHERE 1 = 0;
        DROP TABLE #SalesData;
        RETURN;
    END;

    SET @sql = '
        SELECT ns_sku [SKU], 
        ' + @dynamicCols + '
        ' + @cols + '
        FROM
        (
            SELECT ns_sku, YearMonth, MonthlyAverage
            FROM #SalesData
        ) AS SourceTable
        PIVOT
        (
            MAX(MonthlyAverage)
            FOR YearMonth IN (' + @cols + ')
        ) AS PivotTable
        LEFT JOIN (
          SELECT 
              sk_sku AS [Sku],
              ma_name AS [Make],
              mo_name AS [Model],
              p.md_name AS [Processor],
              sk_harddisk_size AS [Hard Disk],
              sk_ram_size AS [Ram]
          FROM SkuDetails sk
          LEFT JOIN Make ON ma_id = sk_make 
          LEFT JOIN models ON mo_id = sk_model 
          LEFT JOIN MasterData p ON p.md_id = sk_processor AND p.md_type = ''Processor''
          LEFT JOIN MasterData h ON h.md_id = sk_harddisk AND h.md_type = ''HardDiskType''
          LEFT JOIN MasterData r ON r.md_id = sk_ram AND r.md_type = ''RamType''
        ) sk ON sk.[Sku] = ns_sku
        ORDER BY ns_sku;
    ';

    EXEC sp_executesql @sql;

    DROP TABLE #SalesData;
END;
GO
