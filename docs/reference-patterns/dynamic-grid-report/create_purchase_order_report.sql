-- ============================================================
-- Purchase Order Report Stored Procedure & Menu Registration
-- ------------------------------------------------------------
-- One row per PO line in the format:
--   PO | Supplier Name | Make | Model | Processor | Gen | Memory | Storage | Qty |
--   Unit Price | Vat Amt. | Total | Received Qty | Pending Qty |
--   Status | Created On
--
-- Line source (in priority order, so every PO is listed):
--   1. Intransits             - ordered spec entered on the In-Transit screen
--   2. SerialNumbers grouped  - POs without In-Transit lines: uploaded serials
--                               grouped by model / processor / RAM / storage
--   3. PurchaseOrderSummery   - POs with neither (header qty / price only)
-- ============================================================

CREATE OR ALTER PROC dbo.getPurchaseOrderReport
    @rp_only_pending VARCHAR(35) = 'false',
    @rp_supplier INT = 0,
    @rp_date_range VARCHAR(50) = '',
    @rp_user INT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @startDate DATE = NULL;
    DECLARE @endDate DATE = NULL;
    DECLARE @VatRate DECIMAL(5,2) = 5;

    IF @rp_date_range IS NOT NULL AND CHARINDEX(',', @rp_date_range) > 0
    BEGIN
        SET @startDate = TRY_CAST(SUBSTRING(@rp_date_range, 1, CHARINDEX(',', @rp_date_range) - 1) AS DATE);
        SET @endDate = TRY_CAST(SUBSTRING(@rp_date_range, CHARINDEX(',', @rp_date_range) + 1, LEN(@rp_date_range)) AS DATE);
    END;

    DECLARE @ViewPurchaseOrdersCreatedByOthers INT = 0;

    IF EXISTS (
        SELECT 1
        FROM dbo.fn_checkOptionAllocatedByValue(@rp_user, 'ViewPurchaseOrdersCreatedByOthers')
    )
    BEGIN
        SET @ViewPurchaseOrdersCreatedByOthers = 1;
    END;

    ------------------------------------------------------------
    -- 1. Purchase orders in scope (same filters as before)
    ------------------------------------------------------------
    SELECT
        po.po_id,
        ISNULL(s.s_name, '') AS supplier_name,
        ISNULL(po.po_vat_amt_type, '') AS vat_amt_type,
        ISNULL(po.po_received_yn, 'N') AS received_yn,
        po.po_cre_date
    INTO #po
    FROM dbo.PurchaseOrders po
    LEFT JOIN dbo.Suppliers s ON s.s_id = po.po_supplier
    WHERE (
        (ISNULL(po.po_received_yn, 'N') = 'N' AND LOWER(ISNULL(@rp_only_pending, 'false')) = 'true')
        OR (
            LOWER(ISNULL(@rp_only_pending, 'false')) = 'false'
            AND (
                ISNULL(@rp_date_range, '') = ''
                OR @startDate IS NULL
                OR @endDate IS NULL
                OR (CAST(po.po_cre_date AS DATE) BETWEEN @startDate AND @endDate)
            )
        )
    )
    AND (po.po_supplier = @rp_supplier OR ISNULL(@rp_supplier, 0) = 0)
    AND (@ViewPurchaseOrdersCreatedByOthers = 1 OR po.po_cre_by = @rp_user);

    ------------------------------------------------------------
    -- Uploaded serials for those POs, with spec normalised
    -- (RAM >= 1000 is stored in MB, < 1000 in GB)
    ------------------------------------------------------------
    SELECT
        sn.sn_order_no,
        ISNULL(ma.ma_name, '') AS make_name,
        ISNULL(mo.mo_name, '') AS model_name,
        sn.sn_processor,
        ISNULL(p.md_name, '') AS processor_name,
        CASE WHEN ISNULL(sn.sn_ram_size, 0) >= 1000 THEN sn.sn_ram_size / 1000 ELSE ISNULL(sn.sn_ram_size, 0) END AS ram_gb,
        ISNULL(sn.sn_hard_disk_size, 0) AS storage_gb,
        ISNULL(h.md_name, '') AS storage_type,
        ISNULL(sn.sn_purchase_price, 0) AS purchase_price,
        CASE WHEN ISNULL(sn.sn_received_yn, 'N') = 'Y' THEN 1 ELSE 0 END AS is_received
    INTO #sn
    FROM dbo.SerialNumbers sn
    JOIN #po ON #po.po_id = sn.sn_order_no
    LEFT JOIN dbo.Make ma ON ma.ma_id = sn.sn_make
    LEFT JOIN dbo.Models mo ON mo.mo_id = sn.sn_model
    LEFT JOIN dbo.MasterData p ON p.md_type = 'Processor' AND p.md_id = sn.sn_processor
    LEFT JOIN dbo.MasterData h ON h.md_type = 'HardDiskType' AND h.md_id = sn.sn_hard_disk;

    ------------------------------------------------------------
    -- Report lines
    ------------------------------------------------------------
    CREATE TABLE #lines (
        po_id INT,
        make_name NVARCHAR(255),
        model_name NVARCHAR(255),
        processor_id INT,
        processor_name NVARCHAR(100),
        ram_gb INT,
        storage_gb INT,
        storage_type NVARCHAR(100),
        qty INT,
        unit_price DECIMAL(18,2),
        vat_amt DECIMAL(18,2),
        total_amt DECIMAL(18,2),
        received_qty INT
    );

    -- 1. In-Transit lines (ordered spec). Each In-Transit entry creates its own PO,
    --    so received serials are counted per PO.
    INSERT INTO #lines
    SELECT
        i.i_order_no,
        ISNULL(ma.ma_name, ''),
        ISNULL(i.i_model, ''),
        i.i_processor,
        ISNULL(p.md_name, ''),
        CASE WHEN ISNULL(i.i_ram_size, 0) >= 1000 THEN i.i_ram_size / 1000 ELSE ISNULL(i.i_ram_size, 0) END,
        ISNULL(i.i_hard_disk_size, 0),
        ISNULL(h.md_name, ''),
        ISNULL(i.i_ordered_qty, 0),
        CAST(ISNULL(i.i_unit_price, 0) AS DECIMAL(18,2)),
        CAST(ISNULL(i.i_vat_amt, 0) AS DECIMAL(18,2)),
        CAST(ISNULL(i.i_net_amt, 0) AS DECIMAL(18,2)),
        ISNULL(rcv.received_qty, 0)
    FROM dbo.Intransits i
    JOIN #po ON #po.po_id = i.i_order_no
    LEFT JOIN dbo.Make ma ON ma.ma_id = i.i_make
    LEFT JOIN dbo.MasterData p ON p.md_type = 'Processor' AND p.md_id = i.i_processor
    LEFT JOIN dbo.MasterData h ON h.md_type = 'HardDiskType' AND h.md_id = i.i_hard_disk
    OUTER APPLY (
        SELECT SUM(x.is_received) AS received_qty
        FROM #sn x
        WHERE x.sn_order_no = i.i_order_no
    ) rcv;

    -- 2. Fallback: POs without In-Transit lines -> uploaded serials grouped by spec.
    --    Purchase price is ex-VAT; 5% VAT unless the PO amount type is Import
    --    (same rule as getPurchaseReport).
    INSERT INTO #lines
    SELECT
        g.sn_order_no,
        g.make_name,
        g.model_name,
        g.sn_processor,
        g.processor_name,
        g.ram_gb,
        g.storage_gb,
        g.storage_type,
        g.qty,
        CAST(g.total_ex_vat / NULLIF(g.qty, 0) AS DECIMAL(18,2)),
        CAST(CASE WHEN po.vat_amt_type = 'Import' THEN 0 ELSE g.total_ex_vat * @VatRate / 100 END AS DECIMAL(18,2)),
        CAST(CASE WHEN po.vat_amt_type = 'Import' THEN g.total_ex_vat ELSE g.total_ex_vat * (1 + @VatRate / 100) END AS DECIMAL(18,2)),
        g.received_qty
    FROM (
        SELECT
            sn_order_no, make_name, model_name, sn_processor, processor_name, ram_gb, storage_gb, storage_type,
            COUNT(*) AS qty,
            SUM(purchase_price) AS total_ex_vat,
            SUM(is_received) AS received_qty
        FROM #sn
        GROUP BY sn_order_no, make_name, model_name, sn_processor, processor_name, ram_gb, storage_gb, storage_type
    ) g
    JOIN #po po ON po.po_id = g.sn_order_no
    WHERE NOT EXISTS (SELECT 1 FROM dbo.Intransits i WHERE i.i_order_no = g.sn_order_no);

    -- 3. POs with neither In-Transit lines nor uploaded serials -> PO summary.
    INSERT INTO #lines
    SELECT
        po.po_id,
        '', '', NULL, '', 0, 0, '',
        ISNULL(hdr.po_qty, 0),
        CAST(ISNULL(sm.unit_price, 0) AS DECIMAL(18,2)),
        CAST(ISNULL(hdr.po_vat_amt, 0) AS DECIMAL(18,2)),
        CAST(ISNULL(hdr.po_net_amt, 0) AS DECIMAL(18,2)),
        0
    FROM #po po
    JOIN dbo.PurchaseOrders hdr ON hdr.po_id = po.po_id
    OUTER APPLY (
        SELECT TOP 1 pos.pos_purchase_price AS unit_price
        FROM dbo.PurchaseOrderSummery pos
        WHERE pos.pos_po_id = po.po_id
        ORDER BY pos.pos_id
    ) sm
    WHERE NOT EXISTS (SELECT 1 FROM #lines l WHERE l.po_id = po.po_id);

    ------------------------------------------------------------
    -- Output
    ------------------------------------------------------------
    SELECT
        l.po_id AS [PO],
        po.supplier_name AS [Supplier Name],
        l.make_name AS [Make],
        l.model_name AS [Model],
        l.processor_name AS [Processor],
        ISNULL(gen.gen_text, '') AS [Gen],
        l.ram_gb AS [Memory],
        l.storage_gb AS [Storage],
        l.qty AS [Qty],
        l.unit_price AS [Unit Price],
        l.vat_amt AS [Vat Amt.],
        l.total_amt AS [Total],
        l.received_qty AS [Received Qty],
        CASE WHEN l.qty - l.received_qty > 0 THEN l.qty - l.received_qty ELSE 0 END AS [Pending Qty],
        CASE WHEN po.received_yn = 'Y' THEN 'Received' ELSE 'Pending' END AS [Status],
        po.po_cre_date AS [Created On]
    FROM #lines l
    JOIN #po po ON po.po_id = l.po_id
    OUTER APPLY (
        -- Generation: ProcessorHierarchy first, else the 'NNth' token in the processor name
        SELECT CASE
            WHEN ph.ph_generation IS NOT NULL THEN
                CAST(ph.ph_generation AS VARCHAR(10)) +
                CASE
                    WHEN ph.ph_generation % 100 IN (11, 12, 13) THEN 'TH'
                    WHEN ph.ph_generation % 10 = 1 THEN 'ST'
                    WHEN ph.ph_generation % 10 = 2 THEN 'ND'
                    WHEN ph.ph_generation % 10 = 3 THEN 'RD'
                    ELSE 'TH'
                END
            WHEN PATINDEX('%[0-9][0-9][tTsSnNrR][hHtTdD]%', l.processor_name) > 0 THEN
                UPPER(SUBSTRING(l.processor_name, PATINDEX('%[0-9][0-9][tTsSnNrR][hHtTdD]%', l.processor_name), 4))
            WHEN PATINDEX('%[0-9][tTsSnNrR][hHtTdD]%', l.processor_name) > 0 THEN
                UPPER(SUBSTRING(l.processor_name, PATINDEX('%[0-9][tTsSnNrR][hHtTdD]%', l.processor_name), 3))
            ELSE ''
        END AS gen_text
        FROM (SELECT 1 AS x) d
        LEFT JOIN dbo.ProcessorHierarchy ph ON ph.ph_processor_id = l.processor_id
    ) gen
    ORDER BY l.po_id DESC, l.make_name, l.model_name, l.processor_name;

    DROP TABLE #lines;
    DROP TABLE #sn;
    DROP TABLE #po;
END;
GO

-- Register 'Purchase Order Report' under Reports menu (m_parrent = 7)
IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'purchase-order-report')
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Purchase Order Report', 'purchase-order-report', '', 7, 'MenuItem', 1, dbo.GetGulfTime());

    DECLARE @new_menu_id INT = CAST(SCOPE_IDENTITY() AS INT);

    IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @new_menu_id)
    BEGIN
        INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
        VALUES (1, @new_menu_id, 1, dbo.GetGulfTime());
    END;
END;
GO
