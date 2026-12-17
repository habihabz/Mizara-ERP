-- =============================================================
-- Mobile ERP dashboard — one row of today's / this month's KPIs
-- for the staff mobile app (ReportController.getMobileDashboard).
--   @shop  0 = all shops (Daily Cash, expenses, purchase money);
--          online-shop orders and stock are not per shop.
-- Re-runnable.
-- =============================================================
CREATE OR ALTER PROCEDURE dbo.getMobileDashboard
    @shop INT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @today DATE = CAST(dbo.GetGulfTime() AS DATE);
    DECLARE @month_start DATE = DATEFROMPARTS(YEAR(@today), MONTH(@today), 1);
    DECLARE @tomorrow DATE = DATEADD(DAY, 1, @today);
    SET @shop = ISNULL(@shop, 0);

    -- Online-shop orders (cancelled and unpaid online orders are not sales)
    DECLARE @orders_today INT, @sales_today DECIMAL(14,2), @orders_month INT, @sales_month DECIMAL(14,2),
            @new_orders INT, @to_ship INT, @in_transit INT;
    SELECT @orders_today = SUM(CASE WHEN o.so_date >= @today AND o.so_date < @tomorrow THEN 1 ELSE 0 END),
           @sales_today  = SUM(CASE WHEN o.so_date >= @today AND o.so_date < @tomorrow THEN o.so_total ELSE 0 END),
           @orders_month = COUNT(*),
           @sales_month  = SUM(o.so_total)
    FROM dbo.ShopOrders o
    WHERE o.so_date >= @month_start AND o.so_date < @tomorrow
      AND o.so_status NOT IN ('Cancelled', 'Pending Payment');

    SELECT @new_orders = SUM(CASE WHEN o.so_status = 'Placed' THEN 1 ELSE 0 END),
           @to_ship    = SUM(CASE WHEN o.so_status IN ('Confirmed', 'Ready to Ship') THEN 1 ELSE 0 END),
           @in_transit = SUM(CASE WHEN o.so_status IN ('Shipped', 'Out for Delivery') THEN 1 ELSE 0 END)
    FROM dbo.ShopOrders o
    WHERE o.so_status IN ('Placed', 'Confirmed', 'Ready to Ship', 'Shipped', 'Out for Delivery');

    -- Daily Cash for today (summed over shops when @shop = 0)
    DECLARE @dc_rows INT, @dc_open INT, @erp_cash DECIMAL(14,2), @erp_bank DECIMAL(14,2), @expected_cash DECIMAL(14,2);
    SELECT @dc_rows = COUNT(*),
           @dc_open = SUM(CASE WHEN dc.dc_status = 'Open' THEN 1 ELSE 0 END),
           @erp_cash = SUM(ISNULL(dc.dc_erp_cash, 0)),
           @erp_bank = SUM(ISNULL(dc.dc_erp_bank, 0)),
           @expected_cash = SUM(ISNULL(dc.dc_expected_cash, 0))
    FROM dbo.DailyCash dc
    WHERE dc.dc_date = @today AND (@shop = 0 OR dc.dc_shop = @shop);

    -- Expenses (trip expenses of purchase money are counted under purchase money)
    DECLARE @exp_today DECIMAL(14,2), @exp_month DECIMAL(14,2);
    SELECT @exp_today = SUM(CASE WHEN ex.ex_date >= @today AND ex.ex_date < @tomorrow THEN ex.ex_amount ELSE 0 END),
           @exp_month = SUM(ex.ex_amount)
    FROM dbo.Expenses ex
    WHERE ex.ex_date >= @month_start AND ex.ex_date < @tomorrow
      AND ISNULL(ex.ex_payment_mode, '') <> 'Purchase'
      AND (@shop = 0 OR ex.ex_shop = @shop);

    -- Purchase money still out, and settled purchases not yet keyed into the books
    DECLARE @pa_open INT, @pa_taken DECIMAL(14,2), @pa_balance DECIMAL(14,2), @pa_unposted INT, @pa_month DECIMAL(14,2);
    SELECT @pa_open    = SUM(CASE WHEN pa.pa_status = 'Open' THEN 1 ELSE 0 END),
           @pa_taken   = SUM(CASE WHEN pa.pa_status = 'Open' THEN pa.pa_cash_taken + pa.pa_bank_taken ELSE 0 END),
           @pa_balance = SUM(CASE WHEN pa.pa_status = 'Open'
                                  THEN pa.pa_cash_taken + pa.pa_bank_taken - ISNULL(b.paid, 0) - ISNULL(t.spent, 0) ELSE 0 END),
           @pa_unposted = SUM(CASE WHEN pa.pa_status = 'Settled' AND ISNULL(pa.pa_posted_yn, 'N') <> 'Y' THEN 1 ELSE 0 END),
           @pa_month   = SUM(CASE WHEN pa.pa_date >= @month_start AND pa.pa_date < @tomorrow THEN ISNULL(b.billed, 0) ELSE 0 END)
    FROM dbo.PurchaseAdvances pa
    OUTER APPLY (SELECT SUM(pab.pab_paid_amount) AS paid, SUM(pab.pab_bill_amount) AS billed
                 FROM dbo.PurchaseAdvanceBills pab WHERE pab.pab_advance = pa.pa_id) b
    OUTER APPLY (SELECT SUM(ex.ex_amount) AS spent
                 FROM dbo.Expenses ex WHERE ex.ex_purchase_advance = pa.pa_id AND ex.ex_payment_mode = 'Purchase') t
    WHERE (@shop = 0 OR pa.pa_shop = @shop);

    -- Stock (active variants of active products)
    DECLARE @low_stock INT, @out_of_stock INT;
    SELECT @low_stock    = SUM(CASE WHEN pv.pv_stock > 0 AND pv.pv_stock <= ISNULL(pv.pv_low_stock, 0) THEN 1 ELSE 0 END),
           @out_of_stock = SUM(CASE WHEN pv.pv_stock <= 0 THEN 1 ELSE 0 END)
    FROM dbo.ProductVariants pv
    INNER JOIN dbo.Products pr ON pr.pr_id = pv.pv_product
    WHERE pv.pv_active_yn = 'Y' AND pr.pr_active_yn = 'Y';

    SELECT @today                                                  AS md_date,
           ISNULL(@orders_today, 0)                                AS md_orders_today,
           CAST(ISNULL(@sales_today, 0) AS DECIMAL(14,2))          AS md_sales_today,
           ISNULL(@orders_month, 0)                                AS md_orders_month,
           CAST(ISNULL(@sales_month, 0) AS DECIMAL(14,2))          AS md_sales_month,
           ISNULL(@new_orders, 0)                                  AS md_new_orders,
           ISNULL(@to_ship, 0)                                     AS md_to_ship,
           ISNULL(@in_transit, 0)                                  AS md_in_transit,
           CASE WHEN ISNULL(@dc_rows, 0) = 0 THEN 'Not started'
                WHEN ISNULL(@dc_open, 0) > 0 THEN 'Open' ELSE 'Closed' END AS md_cash_status,
           CAST(ISNULL(@erp_cash, 0) AS DECIMAL(14,2))             AS md_erp_cash,
           CAST(ISNULL(@erp_bank, 0) AS DECIMAL(14,2))             AS md_erp_bank,
           CAST(ISNULL(@expected_cash, 0) AS DECIMAL(14,2))        AS md_expected_cash,
           CAST(ISNULL(@exp_today, 0) AS DECIMAL(14,2))            AS md_expenses_today,
           CAST(ISNULL(@exp_month, 0) AS DECIMAL(14,2))            AS md_expenses_month,
           ISNULL(@pa_open, 0)                                     AS md_pa_open_count,
           CAST(ISNULL(@pa_taken, 0) AS DECIMAL(14,2))             AS md_pa_open_taken,
           CAST(ISNULL(@pa_balance, 0) AS DECIMAL(14,2))           AS md_pa_open_balance,
           ISNULL(@pa_unposted, 0)                                 AS md_pa_unposted,
           CAST(ISNULL(@pa_month, 0) AS DECIMAL(14,2))             AS md_purchases_month,
           ISNULL(@low_stock, 0)                                   AS md_low_stock,
           ISNULL(@out_of_stock, 0)                                AS md_out_of_stock;
END;
GO
