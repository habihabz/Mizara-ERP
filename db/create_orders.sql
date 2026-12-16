/* =====================================================================================================
   Mizara ERP — online shop orders: checkout (Razorpay / cash on delivery), stock, order status,
   Delhivery shipping (auto-created shipments + tracking) and the status timeline shown everywhere.
   Run after create_products.sql, create_shop.sql and create_shop_customers.sql. Re-runnable.

   Tables : ShopOrders (so_), ShopOrderItems (soi_), ShopOrderEvents (soe_ = status timeline)
   Status : Pending Payment → Placed → Confirmed → Ready to Ship (Delhivery AWB created) → Shipped
            → Out for Delivery → Delivered;  side exits: Cancelled, RTO (returning) → Returned
   Payment: Pending, Paid, COD, Collected, Cancelled, Refund Due, Refunded
   Stock  : taken when the order is placed (StockLedger 'Online Order'), given back on cancel
            ('Order Cancel') and when a returned parcel arrives ('Return').
   Secrets (Razorpay keys, Delhivery token) live in /etc/mizara/mizara.env — never in this table set.
   ===================================================================================================== */

IF OBJECT_ID('dbo.ShopOrders', 'U') IS NULL
CREATE TABLE dbo.ShopOrders
(
    so_id                   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ShopOrders PRIMARY KEY,
    so_no                   VARCHAR(20)    NOT NULL,          -- MZ26000123
    so_customer             INT            NOT NULL CONSTRAINT FK_ShopOrders_Customer REFERENCES dbo.ShopCustomers (sc_id),
    so_date                 DATETIME       NOT NULL CONSTRAINT DF_ShopOrders_Date DEFAULT (dbo.GetGulfTime()),
    so_status               VARCHAR(20)    NOT NULL,
    so_payment_mode         VARCHAR(10)    NOT NULL,          -- COD / Prepaid
    so_payment_status       VARCHAR(20)    NOT NULL,
    so_razorpay_order_id    VARCHAR(40)    NULL,
    so_razorpay_payment_id  VARCHAR(40)    NULL,
    so_paid_date            DATETIME       NULL,
    -- delivery address (copied, so later address edits never change an order)
    so_ship_name            NVARCHAR(100)  NOT NULL,
    so_ship_phone           VARCHAR(20)    NOT NULL,
    so_ship_line1           NVARCHAR(200)  NOT NULL,
    so_ship_line2           NVARCHAR(200)  NULL,
    so_ship_landmark        NVARCHAR(100)  NULL,
    so_ship_city            NVARCHAR(60)   NOT NULL,
    so_ship_district        NVARCHAR(60)   NULL,
    so_ship_state           NVARCHAR(60)   NOT NULL,
    so_ship_pincode         VARCHAR(6)     NOT NULL,
    so_ship_country         NVARCHAR(40)   NOT NULL CONSTRAINT DF_ShopOrders_Country DEFAULT ('India'),
    -- money (prices include GST)
    so_mrp_total            DECIMAL(14,2)  NOT NULL CONSTRAINT DF_ShopOrders_Mrp DEFAULT (0),
    so_items_total          DECIMAL(14,2)  NOT NULL,
    so_shipping_fee         DECIMAL(14,2)  NOT NULL CONSTRAINT DF_ShopOrders_Ship DEFAULT (0),
    so_cod_fee              DECIMAL(14,2)  NOT NULL CONSTRAINT DF_ShopOrders_CodFee DEFAULT (0),
    so_total                DECIMAL(14,2)  NOT NULL,
    so_gst_total            DECIMAL(14,2)  NOT NULL CONSTRAINT DF_ShopOrders_Gst DEFAULT (0),
    so_item_count           INT            NOT NULL CONSTRAINT DF_ShopOrders_Items DEFAULT (0),
    so_customer_notes       NVARCHAR(300)  NULL,
    -- parcel (from product weights / sizes; editable in the ERP before the shipment is created)
    so_weight_g             INT            NULL,
    so_length_cm            DECIMAL(6,1)   NULL,
    so_width_cm             DECIMAL(6,1)   NULL,
    so_height_cm            DECIMAL(6,1)   NULL,
    -- courier
    so_courier              VARCHAR(20)    NULL,              -- Delhivery
    so_awb                  VARCHAR(30)    NULL,
    so_courier_pushed_date  DATETIME       NULL,
    so_push_attempts        INT            NOT NULL CONSTRAINT DF_ShopOrders_Push DEFAULT (0),
    so_courier_error        NVARCHAR(500)  NULL,
    so_courier_status       NVARCHAR(60)   NULL,              -- Delhivery's own words: Manifested, In Transit, Dispatched…
    so_courier_status_type  VARCHAR(5)     NULL,              -- UD / PU / DL / RT / CN
    so_courier_status_date  DATETIME       NULL,
    so_courier_location     NVARCHAR(100)  NULL,
    so_courier_instructions NVARCHAR(300)  NULL,
    so_expected_date        DATETIME       NULL,
    so_tracked_date         DATETIME       NULL,
    so_delivered_date       DATETIME       NULL,
    so_cancel_reason        NVARCHAR(300)  NULL,
    so_cancelled_by         VARCHAR(10)    NULL,              -- Customer / Staff / System
    so_cre_date             DATETIME       NOT NULL CONSTRAINT DF_ShopOrders_CreDate DEFAULT (dbo.GetGulfTime()),
    so_upd_by               INT            NULL,
    so_upd_date             DATETIME       NULL,
    CONSTRAINT UQ_ShopOrders_No UNIQUE (so_no)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ShopOrders_Customer')
    CREATE INDEX IX_ShopOrders_Customer ON dbo.ShopOrders (so_customer, so_date DESC);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ShopOrders_Status')
    CREATE INDEX IX_ShopOrders_Status ON dbo.ShopOrders (so_status, so_date DESC);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_ShopOrders_Razorpay')
    CREATE UNIQUE INDEX UX_ShopOrders_Razorpay ON dbo.ShopOrders (so_razorpay_order_id) WHERE so_razorpay_order_id IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ShopOrders_Awb')
    CREATE INDEX IX_ShopOrders_Awb ON dbo.ShopOrders (so_awb) WHERE so_awb IS NOT NULL;
GO

IF OBJECT_ID('dbo.ShopOrderItems', 'U') IS NULL
CREATE TABLE dbo.ShopOrderItems
(
    soi_id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ShopOrderItems PRIMARY KEY,
    soi_order         INT            NOT NULL CONSTRAINT FK_ShopOrderItems_Order REFERENCES dbo.ShopOrders (so_id),
    soi_variant       INT            NOT NULL CONSTRAINT FK_ShopOrderItems_Variant REFERENCES dbo.ProductVariants (pv_id),
    soi_product       INT            NOT NULL,
    soi_name          NVARCHAR(200)  NOT NULL,
    soi_variant_name  NVARCHAR(150)  NULL,
    soi_sku           NVARCHAR(40)   NULL,
    soi_slug          VARCHAR(150)   NULL,
    soi_hsn           VARCHAR(10)    NULL,
    soi_gst_rate      DECIMAL(5,2)   NOT NULL CONSTRAINT DF_ShopOrderItems_Gst DEFAULT (0),
    soi_mrp           DECIMAL(14,2)  NULL,
    soi_price         DECIMAL(14,2)  NOT NULL,
    soi_qty           INT            NOT NULL,
    soi_total         DECIMAL(14,2)  NOT NULL,
    soi_image         VARCHAR(100)   NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ShopOrderItems_Order')
    CREATE INDEX IX_ShopOrderItems_Order ON dbo.ShopOrderItems (soi_order);
GO

IF OBJECT_ID('dbo.ShopOrderEvents', 'U') IS NULL
CREATE TABLE dbo.ShopOrderEvents
(
    soe_id         INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ShopOrderEvents PRIMARY KEY,
    soe_order      INT            NOT NULL CONSTRAINT FK_ShopOrderEvents_Order REFERENCES dbo.ShopOrders (so_id),
    soe_date       DATETIME       NOT NULL CONSTRAINT DF_ShopOrderEvents_Date DEFAULT (dbo.GetGulfTime()),
    soe_status     VARCHAR(20)    NULL,            -- order status after this event (NULL = note only)
    soe_title      NVARCHAR(120)  NOT NULL,
    soe_note       NVARCHAR(500)  NULL,
    soe_source     VARCHAR(12)    NOT NULL,        -- Customer / Staff / Delhivery / Razorpay / System
    soe_public_yn  CHAR(1)        NOT NULL CONSTRAINT DF_ShopOrderEvents_Public DEFAULT ('Y'),   -- shown to the customer
    soe_user       INT            NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_ShopOrderEvents_Order')
    CREATE INDEX IX_ShopOrderEvents_Order ON dbo.ShopOrderEvents (soe_order, soe_date);
GO

/* ============================== Settings (ERP > Constants) ============================== */
DECLARE @c TABLE (k VARCHAR(50), n NVARCHAR(100), v NVARCHAR(200), d NVARCHAR(400));
INSERT @c VALUES
 ('SHOP_SHIPPING_FEE',         N'Online shop: delivery charge (₹)',            '0',    'Charged on every order below the free-delivery amount.'),
 ('SHOP_FREE_SHIPPING_ABOVE',  N'Online shop: free delivery from (₹)',         '0',    'Orders at or above this amount ship free. 0 = always charge SHOP_SHIPPING_FEE.'),
 ('SHOP_COD_ENABLED',          'Online shop: cash on delivery (Y/N)',         'Y',    'Y = customers may choose cash on delivery (only products marked COD).'),
 ('SHOP_COD_FEE',              N'Online shop: COD charge (₹)',                 '0',    'Extra charge for cash on delivery orders.'),
 ('SHOP_COD_MAX',              N'Online shop: COD maximum order (₹)',          '5000', 'Orders above this amount must be paid online. 0 = no limit.'),
 ('SHOP_MIN_ORDER',            N'Online shop: minimum order (₹)',              '0',    'Smallest order value accepted. 0 = no minimum.'),
 ('SHOP_PENDING_PAYMENT_MINS', 'Online shop: unpaid order expiry (minutes)',  '60',   'Online-payment orders not paid within this time are cancelled and their stock released.'),
 ('DELHIVERY_AUTO_PUSH',       'Delhivery: create shipments automatically (Y/N)', 'Y', 'Y = every new paid / COD order is sent to Delhivery within a few minutes. N = staff press "Send to Delhivery".'),
 ('DELHIVERY_PICKUP_LOCATION', 'Delhivery: pickup location name',             '',     'The warehouse name exactly as registered in the Delhivery One portal (Settings > Pickup locations).'),
 ('DELHIVERY_SHIPPING_MODE',   'Delhivery: shipping mode',                    'Surface', 'Surface or Express.'),
 ('DELHIVERY_DEFAULT_WEIGHT_G','Delhivery: default item weight (g)',          '200',  'Used for products without a packed weight.'),
 ('SHOP_SELLER_NAME',          'Online shop: seller name on shipments',       'Mizara Fancy Store', 'Printed as the seller on Delhivery labels.');
INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
SELECT k, n, 'Text', v, d, 1, dbo.GetGulfTime() FROM @c WHERE NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = k);
GO

/* ============================== Helpers ============================== */
CREATE OR ALTER FUNCTION dbo.fn_shopConst (@key VARCHAR(50))
RETURNS NVARCHAR(200)
AS
BEGIN
    RETURN (SELECT TOP 1 LTRIM(RTRIM(cn_value)) FROM dbo.Constants WHERE cn_key = @key);
END;
GO

-- Position in the normal flow (side exits ranked so they never get overwritten by a late scan).
CREATE OR ALTER FUNCTION dbo.fn_shopOrderRank (@status VARCHAR(20))
RETURNS INT
AS
BEGIN
    RETURN CASE @status WHEN 'Pending Payment' THEN 0 WHEN 'Placed' THEN 1 WHEN 'Confirmed' THEN 2 WHEN 'Ready to Ship' THEN 3
                        WHEN 'Shipped' THEN 4 WHEN 'Out for Delivery' THEN 5 WHEN 'Delivered' THEN 6 WHEN 'RTO' THEN 7
                        WHEN 'Returned' THEN 8 WHEN 'Cancelled' THEN 9 ELSE -1 END;
END;
GO

CREATE OR ALTER PROCEDURE dbo.shopAddOrderEvent @order INT, @status VARCHAR(20), @title NVARCHAR(120), @note NVARCHAR(500),
                                               @source VARCHAR(12), @public CHAR(1) = 'Y', @user INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.ShopOrderEvents (soe_order, soe_status, soe_title, soe_note, soe_source, soe_public_yn, soe_user)
    VALUES (@order, @status, @title, NULLIF(LTRIM(RTRIM(@note)), ''), @source, ISNULL(@public, 'Y'), @user);
END;
GO

/* Gives stock back for every line of an order (cancel / returned parcel). */
CREATE OR ALTER PROCEDURE dbo.shopRestoreOrderStock @order INT, @type VARCHAR(20), @user INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @no VARCHAR(20) = (SELECT so_no FROM dbo.ShopOrders WHERE so_id = @order);
    DECLARE @l TABLE (variant INT PRIMARY KEY, qty INT);
    INSERT @l SELECT soi_variant, SUM(soi_qty) FROM dbo.ShopOrderItems WHERE soi_order = @order GROUP BY soi_variant;

    UPDATE pv SET pv_stock = pv.pv_stock + l.qty
    FROM dbo.ProductVariants pv WITH (UPDLOCK, HOLDLOCK) JOIN @l l ON l.variant = pv.pv_id;

    INSERT INTO dbo.StockLedger (stl_variant, stl_qty, stl_type, stl_ref, stl_balance, stl_remarks, stl_cre_by)
    SELECT l.variant, l.qty, @type, @no, pv.pv_stock, CONCAT('Shop order ', @no), @user
    FROM @l l JOIN dbo.ProductVariants pv ON pv.pv_id = l.variant;
END;
GO

/* ============================== Shop (customer) ============================== */

/* Checkout. @json = { address_id, payment_mode: COD|Prepaid, notes, items: [{variant, qty}] }.
   Re-prices from the catalogue, checks stock / COD rules, takes the stock and writes the first timeline event. */
CREATE OR ALTER PROCEDURE dbo.shopPlaceOrder @customer INT, @json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF ISJSON(@json) <> 1 BEGIN SELECT 0 AS id, 'Invalid request' AS message; RETURN; END;

    DECLARE @addr INT = TRY_CAST(JSON_VALUE(@json, '$.address_id') AS INT),
            @mode VARCHAR(10) = JSON_VALUE(@json, '$.payment_mode'),
            @notes NVARCHAR(300) = NULLIF(LEFT(LTRIM(RTRIM(ISNULL(JSON_VALUE(@json, '$.notes'), ''))), 300), '');

    IF NOT EXISTS (SELECT 1 FROM dbo.ShopCustomers WHERE sc_id = @customer AND sc_active_yn = 'Y')
    BEGIN SELECT 0 AS id, 'Please sign in again' AS message; RETURN; END;
    IF ISNULL(@mode, '') NOT IN ('COD', 'Prepaid') BEGIN SELECT 0 AS id, 'Choose a payment method' AS message; RETURN; END;

    DECLARE @a TABLE (name NVARCHAR(100), phone VARCHAR(20), line1 NVARCHAR(200), line2 NVARCHAR(200), landmark NVARCHAR(100),
                      city NVARCHAR(60), district NVARCHAR(60), state NVARCHAR(60), pincode VARCHAR(6), country NVARCHAR(40));
    INSERT @a SELECT sca_name, sca_phone, sca_line1, sca_line2, sca_landmark, sca_city, sca_district, sca_state, sca_pincode, ISNULL(sca_country, 'India')
    FROM dbo.ShopCustomerAddresses WHERE sca_id = @addr AND sca_customer = @customer AND sca_active_yn = 'Y';
    IF NOT EXISTS (SELECT 1 FROM @a) BEGIN SELECT 0 AS id, 'Choose a delivery address' AS message; RETURN; END;

    DECLARE @items TABLE (variant INT PRIMARY KEY, qty INT);
    INSERT @items
    SELECT variant, SUM(qty) FROM OPENJSON(@json, '$.items') WITH (variant INT '$.variant', qty INT '$.qty')
    WHERE variant IS NOT NULL GROUP BY variant;
    IF NOT EXISTS (SELECT 1 FROM @items) BEGIN SELECT 0 AS id, 'Your cart is empty' AS message; RETURN; END;
    IF (SELECT COUNT(*) FROM @items) > 30 BEGIN SELECT 0 AS id, 'Too many different items in one order (max 30)' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @items WHERE ISNULL(qty, 0) < 1 OR qty > 10) BEGIN SELECT 0 AS id, 'Quantity must be between 1 and 10' AS message; RETURN; END;

    DECLARE @defWeight INT = ISNULL(TRY_CAST(dbo.fn_shopConst('DELHIVERY_DEFAULT_WEIGHT_G') AS INT), 200);

    BEGIN TRAN;
    DECLARE @lines TABLE (variant INT PRIMARY KEY, product INT, name NVARCHAR(200), vname NVARCHAR(150), sku NVARCHAR(40), slug VARCHAR(150),
                          hsn VARCHAR(10), gst DECIMAL(5,2), mrp DECIMAL(14,2), price DECIMAL(14,2), qty INT, stock DECIMAL(12,2),
                          cod CHAR(1), weight INT, len DECIMAL(6,1), wid DECIMAL(6,1), hei DECIMAL(6,1), image VARCHAR(100), ok CHAR(1));
    INSERT @lines
    SELECT pv.pv_id, p.pr_id, p.pr_name, pv.pv_name, pv.pv_sku, p.pr_slug, p.pr_hsn, p.pr_gst_rate, pv.pv_mrp, pv.pv_price, i.qty, pv.pv_stock,
           p.pr_cod_yn, ISNULL(NULLIF(pv.pv_weight_g, 0), ISNULL(NULLIF(p.pr_weight_g, 0), @defWeight)), p.pr_length_cm, p.pr_width_cm, p.pr_height_cm,
           COALESCE((SELECT TOP 1 im.pi_file FROM dbo.ProductImages im WHERE im.pi_product = p.pr_id AND im.pi_variant = pv.pv_id ORDER BY im.pi_sort, im.pi_id),
                    (SELECT TOP 1 im.pi_file FROM dbo.ProductImages im WHERE im.pi_product = p.pr_id ORDER BY im.pi_sort, im.pi_id)),
           CASE WHEN pv.pv_active_yn = 'Y' AND pv.pv_price > 0 AND EXISTS (SELECT 1 FROM dbo.vw_ShopProducts v WHERE v.pr_id = p.pr_id) THEN 'Y' ELSE 'N' END
    FROM @items i
    JOIN dbo.ProductVariants pv WITH (UPDLOCK, HOLDLOCK) ON pv.pv_id = i.variant
    JOIN dbo.Products p ON p.pr_id = pv.pv_product;

    IF (SELECT COUNT(*) FROM @lines) <> (SELECT COUNT(*) FROM @items) OR EXISTS (SELECT 1 FROM @lines WHERE ok = 'N')
    BEGIN ROLLBACK; SELECT 0 AS id, N'Some items are no longer available — please check your cart' AS message; RETURN; END;

    DECLARE @short NVARCHAR(300) = (SELECT TOP 1 CASE WHEN stock <= 0 THEN CONCAT(name, ISNULL(' (' + vname + ')', ''), ' is sold out')
                                                      ELSE CONCAT('Only ', CAST(CAST(stock AS INT) AS VARCHAR(10)), ' left of ', name, ISNULL(' (' + vname + ')', '')) END
                                    FROM @lines WHERE qty > stock);
    IF @short IS NOT NULL BEGIN ROLLBACK; SELECT 0 AS id, @short AS message; RETURN; END;

    DECLARE @sub DECIMAL(14,2) = (SELECT SUM(price * qty) FROM @lines),
            @mrpTotal DECIMAL(14,2) = (SELECT SUM(CASE WHEN mrp > price THEN mrp ELSE price END * qty) FROM @lines),
            @gst DECIMAL(14,2) = (SELECT SUM(ROUND(price * qty * gst / (100 + gst), 2)) FROM @lines),
            @count INT = (SELECT SUM(qty) FROM @lines),
            @weight INT = (SELECT SUM(weight * qty) FROM @lines),
            @len DECIMAL(6,1) = (SELECT MAX(len) FROM @lines), @wid DECIMAL(6,1) = (SELECT MAX(wid) FROM @lines),
            @hei DECIMAL(6,1) = (SELECT CASE WHEN SUM(hei * qty) > 999 THEN 999 ELSE SUM(hei * qty) END FROM @lines);

    DECLARE @minOrder DECIMAL(14,2) = ISNULL(TRY_CAST(dbo.fn_shopConst('SHOP_MIN_ORDER') AS DECIMAL(14,2)), 0),
            @fee DECIMAL(14,2) = ISNULL(TRY_CAST(dbo.fn_shopConst('SHOP_SHIPPING_FEE') AS DECIMAL(14,2)), 0),
            @freeAbove DECIMAL(14,2) = ISNULL(TRY_CAST(dbo.fn_shopConst('SHOP_FREE_SHIPPING_ABOVE') AS DECIMAL(14,2)), 0),
            @codFee DECIMAL(14,2) = 0;
    IF @minOrder > 0 AND @sub < @minOrder
    BEGIN ROLLBACK; SELECT 0 AS id, CONCAT(N'Minimum order is ₹', CAST(@minOrder AS VARCHAR(20))) AS message; RETURN; END;
    IF @freeAbove > 0 AND @sub >= @freeAbove SET @fee = 0;

    IF @mode = 'COD'
    BEGIN
        DECLARE @codMax DECIMAL(14,2) = ISNULL(TRY_CAST(dbo.fn_shopConst('SHOP_COD_MAX') AS DECIMAL(14,2)), 0);
        DECLARE @noCod NVARCHAR(200) = (SELECT TOP 1 name FROM @lines WHERE cod <> 'Y');
        IF ISNULL(dbo.fn_shopConst('SHOP_COD_ENABLED'), 'Y') <> 'Y'
        BEGIN ROLLBACK; SELECT 0 AS id, N'Cash on delivery is not available right now — please pay online' AS message; RETURN; END;
        IF @noCod IS NOT NULL
        BEGIN ROLLBACK; SELECT 0 AS id, CONCAT('Cash on delivery is not available for ', @noCod, N' — please pay online') AS message; RETURN; END;
        SET @codFee = ISNULL(TRY_CAST(dbo.fn_shopConst('SHOP_COD_FEE') AS DECIMAL(14,2)), 0);
        IF @codMax > 0 AND @sub + @fee + @codFee > @codMax
        BEGIN ROLLBACK; SELECT 0 AS id, CONCAT(N'Cash on delivery is available up to ₹', CAST(@codMax AS VARCHAR(20)), N' — please pay online') AS message; RETURN; END;
    END;

    DECLARE @total DECIMAL(14,2) = @sub + @fee + @codFee,
            @status VARCHAR(20) = CASE WHEN @mode = 'COD' THEN 'Placed' ELSE 'Pending Payment' END;

    INSERT INTO dbo.ShopOrders (so_no, so_customer, so_status, so_payment_mode, so_payment_status,
           so_ship_name, so_ship_phone, so_ship_line1, so_ship_line2, so_ship_landmark, so_ship_city, so_ship_district, so_ship_state, so_ship_pincode, so_ship_country,
           so_mrp_total, so_items_total, so_shipping_fee, so_cod_fee, so_total, so_gst_total, so_item_count, so_customer_notes,
           so_weight_g, so_length_cm, so_width_cm, so_height_cm)
    SELECT CONCAT('T', LEFT(REPLACE(CAST(NEWID() AS VARCHAR(36)), '-', ''), 19)), @customer, @status, @mode, CASE WHEN @mode = 'COD' THEN 'COD' ELSE 'Pending' END,
           name, phone, line1, line2, landmark, city, district, state, pincode, country,
           @mrpTotal, @sub, @fee, @codFee, @total, @gst, @count, @notes,
           @weight, @len, @wid, @hei
    FROM @a;
    DECLARE @id INT = CAST(SCOPE_IDENTITY() AS INT);
    DECLARE @no VARCHAR(20) = CONCAT('MZ', FORMAT(dbo.GetGulfTime(), 'yy'), RIGHT(CONCAT('000000', @id), 6));
    UPDATE dbo.ShopOrders SET so_no = @no WHERE so_id = @id;

    INSERT INTO dbo.ShopOrderItems (soi_order, soi_variant, soi_product, soi_name, soi_variant_name, soi_sku, soi_slug, soi_hsn, soi_gst_rate,
                                    soi_mrp, soi_price, soi_qty, soi_total, soi_image)
    SELECT @id, variant, product, name, vname, sku, slug, hsn, gst, mrp, price, qty, price * qty, image FROM @lines;

    UPDATE pv SET pv_stock = pv.pv_stock - l.qty FROM dbo.ProductVariants pv JOIN @lines l ON l.variant = pv.pv_id;
    INSERT INTO dbo.StockLedger (stl_variant, stl_qty, stl_type, stl_ref, stl_balance, stl_remarks)
    SELECT l.variant, -l.qty, 'Online Order', @no, l.stock - l.qty, CONCAT('Shop order ', @no) FROM @lines l;

    IF @mode = 'COD'
        EXEC dbo.shopAddOrderEvent @id, 'Placed', N'Order placed', N'Cash on delivery', 'Customer';
    ELSE
        EXEC dbo.shopAddOrderEvent @id, 'Pending Payment', N'Order created', N'Waiting for online payment', 'Customer';
    COMMIT;

    SELECT @id AS id, @no AS message, @no AS so_no, @total AS so_total, @status AS so_status;
END;
GO

CREATE OR ALTER PROCEDURE dbo.shopSetRazorpayOrder @id INT, @rzp VARCHAR(40)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.ShopOrders SET so_razorpay_order_id = @rzp, so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id AND so_status = 'Pending Payment';
    IF @@ROWCOUNT > 0 SELECT @id AS id, 'Success' AS message; ELSE SELECT 0 AS id, 'This order is no longer waiting for payment' AS message;
END;
GO

/* Razorpay confirmed the payment (checkout callback with a verified signature, or the webhook). Safe to call twice. */
CREATE OR ALTER PROCEDURE dbo.shopMarkOrderPaid @rzp VARCHAR(40), @payment VARCHAR(40), @source VARCHAR(12)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRAN;
    DECLARE @id INT, @status VARCHAR(20), @pay VARCHAR(20), @no VARCHAR(20);
    SELECT @id = so_id, @status = so_status, @pay = so_payment_status, @no = so_no
    FROM dbo.ShopOrders WITH (UPDLOCK, HOLDLOCK) WHERE so_razorpay_order_id = @rzp;
    IF @id IS NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Order not found' AS message; RETURN; END;
    IF @pay IN ('Paid', 'Refund Due', 'Refunded') BEGIN COMMIT; SELECT @id AS id, @no AS message, @status AS so_status; RETURN; END;

    IF @status = 'Cancelled'
    BEGIN   -- paid after the unpaid order had expired: money must go back
        UPDATE dbo.ShopOrders SET so_payment_status = 'Refund Due', so_razorpay_payment_id = @payment, so_paid_date = dbo.GetGulfTime(), so_upd_date = dbo.GetGulfTime()
        WHERE so_id = @id;
        EXEC dbo.shopAddOrderEvent @id, NULL, N'Payment received after the order expired', N'Refund this payment in the Razorpay dashboard', @source, 'N';
        EXEC dbo.shopAddOrderEvent @id, NULL, N'Payment received — refund started', N'This order had already expired, so the amount will be refunded', 'System', 'Y';
        COMMIT;
        SELECT @id AS id, @no AS message, 'Cancelled' AS so_status;
        RETURN;
    END;

    UPDATE dbo.ShopOrders
    SET so_payment_status = 'Paid', so_razorpay_payment_id = @payment, so_paid_date = dbo.GetGulfTime(),
        so_status = CASE WHEN so_status = 'Pending Payment' THEN 'Placed' ELSE so_status END, so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id;
    EXEC dbo.shopAddOrderEvent @id, 'Placed', N'Order placed', N'Paid online', @source;
    COMMIT;
    SELECT @id AS id, @no AS message, 'Placed' AS so_status;
END;
GO

/* Cancels an order and gives the stock back. Callers check who may cancel; a Delhivery shipment must be cancelled first (C#). */
CREATE OR ALTER PROCEDURE dbo.shopCancelOrderCore @id INT, @reason NVARCHAR(300), @by VARCHAR(10), @user INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRAN;
    DECLARE @status VARCHAR(20), @pay VARCHAR(20), @awb VARCHAR(30);
    SELECT @status = so_status, @pay = so_payment_status, @awb = so_awb FROM dbo.ShopOrders WITH (UPDLOCK, HOLDLOCK) WHERE so_id = @id;
    IF @status IS NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Order not found' AS message; RETURN; END;
    IF @status = 'Cancelled' BEGIN ROLLBACK; SELECT 0 AS id, 'This order is already cancelled' AS message; RETURN; END;
    IF dbo.fn_shopOrderRank(@status) >= 4 BEGIN ROLLBACK; SELECT 0 AS id, CONCAT('An order that is ', LOWER(@status), ' cannot be cancelled') AS message; RETURN; END;
    IF @awb IS NOT NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Cancel the Delhivery shipment first' AS message; RETURN; END;

    UPDATE dbo.ShopOrders
    SET so_status = 'Cancelled', so_cancel_reason = NULLIF(LTRIM(RTRIM(@reason)), ''), so_cancelled_by = @by,
        so_payment_status = CASE WHEN so_payment_status = 'Paid' THEN 'Refund Due' WHEN so_payment_status IN ('Pending', 'COD') THEN 'Cancelled' ELSE so_payment_status END,
        so_upd_by = @user, so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id;
    EXEC dbo.shopRestoreOrderStock @id, 'Order Cancel', @user;
    DECLARE @title NVARCHAR(120) = CASE @by WHEN 'Customer' THEN N'Cancelled by you' WHEN 'System' THEN N'Cancelled — payment not completed' ELSE N'Order cancelled' END;
    EXEC dbo.shopAddOrderEvent @id, 'Cancelled', @title, @reason, @by, 'Y', @user;
    IF @pay = 'Paid'
        EXEC dbo.shopAddOrderEvent @id, NULL, N'Refund due', N'Refund the online payment in the Razorpay dashboard, then mark it refunded', 'System', 'N';
    COMMIT;
    SELECT @id AS id, 'Order cancelled' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.shopCustomerCancelOrder @customer INT, @no VARCHAR(20), @reason NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @status VARCHAR(20);
    SELECT @id = so_id, @status = so_status FROM dbo.ShopOrders WHERE so_no = @no AND so_customer = @customer;
    IF @id IS NULL BEGIN SELECT 0 AS id, 'Order not found' AS message; RETURN; END;
    IF @status = 'Cancelled' BEGIN SELECT 0 AS id, 'This order is already cancelled' AS message; RETURN; END;
    IF @status NOT IN ('Pending Payment', 'Placed', 'Confirmed')
    BEGIN SELECT 0 AS id, N'This order is already being packed or shipped — please contact us to cancel it' AS message; RETURN; END;
    EXEC dbo.shopCancelOrderCore @id, @reason, 'Customer', NULL;
END;
GO

/* Online-payment orders left unpaid are cancelled and their stock released (run by the order worker). */
CREATE OR ALTER PROCEDURE dbo.shopExpirePendingOrders
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @mins INT = ISNULL(TRY_CAST(dbo.fn_shopConst('SHOP_PENDING_PAYMENT_MINS') AS INT), 60);
    IF @mins < 15 SET @mins = 15;
    DECLARE @ids TABLE (id INT);
    INSERT @ids SELECT so_id FROM dbo.ShopOrders
    WHERE so_status = 'Pending Payment' AND so_payment_status = 'Pending' AND so_date < DATEADD(MINUTE, -@mins, dbo.GetGulfTime());
    DECLARE @id INT, @n INT = 0;
    WHILE EXISTS (SELECT 1 FROM @ids)
    BEGIN
        SELECT TOP 1 @id = id FROM @ids;
        DELETE @ids WHERE id = @id;
        EXEC dbo.shopCancelOrderCore @id, N'Online payment was not completed', 'System', NULL;
        SET @n += 1;
    END;
    SELECT @n AS id, CONCAT(@n, ' expired') AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.shopGetOrders @customer INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT o.so_id, o.so_no, o.so_date, o.so_status, o.so_payment_mode, o.so_payment_status, o.so_total, o.so_item_count,
           o.so_awb, o.so_courier_status, o.so_expected_date, o.so_delivered_date, f.soi_name AS first_item, f.soi_image AS first_image,
           (SELECT COUNT(*) FROM dbo.ShopOrderItems x WHERE x.soi_order = o.so_id) AS line_count
    FROM dbo.ShopOrders o
    OUTER APPLY (SELECT TOP 1 soi_name, soi_image FROM dbo.ShopOrderItems WHERE soi_order = o.so_id ORDER BY soi_id) f
    WHERE o.so_customer = @customer
    ORDER BY o.so_id DESC;
END;
GO

/* One order for the shop: by its customer (@customer) or, for the public tracking page, by order no. + delivery mobile (@phone).
   3 result sets: order, items, public timeline. */
CREATE OR ALTER PROCEDURE dbo.shopGetOrder @no VARCHAR(20), @customer INT = NULL, @phone VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT;
    IF @customer IS NOT NULL
        SELECT @id = so_id FROM dbo.ShopOrders WHERE so_no = @no AND so_customer = @customer;
    ELSE IF LEN(ISNULL(@phone, '')) >= 10
        SELECT @id = so_id FROM dbo.ShopOrders
        WHERE so_no = @no AND RIGHT(REPLACE(REPLACE(REPLACE(so_ship_phone, ' ', ''), '-', ''), '+', ''), 10) = RIGHT(@phone, 10);

    SELECT o.so_id, o.so_no, o.so_date, o.so_status, o.so_payment_mode, o.so_payment_status, o.so_paid_date, o.so_razorpay_order_id,
           o.so_ship_name, o.so_ship_phone, o.so_ship_line1, o.so_ship_line2, o.so_ship_landmark, o.so_ship_city, o.so_ship_district,
           o.so_ship_state, o.so_ship_pincode, o.so_ship_country,
           o.so_mrp_total, o.so_items_total, o.so_shipping_fee, o.so_cod_fee, o.so_total, o.so_gst_total, o.so_item_count, o.so_customer_notes,
           o.so_courier, o.so_awb, o.so_courier_status, o.so_courier_location, o.so_courier_status_date, o.so_expected_date, o.so_delivered_date,
           o.so_cancel_reason,
           CASE WHEN o.so_status IN ('Pending Payment', 'Placed', 'Confirmed') THEN 'Y' ELSE 'N' END AS can_cancel,
           CASE WHEN o.so_status = 'Pending Payment' AND o.so_payment_status = 'Pending' THEN 'Y' ELSE 'N' END AS can_pay
    FROM dbo.ShopOrders o WHERE o.so_id = @id;

    SELECT soi_variant, soi_name, soi_variant_name, soi_slug, soi_mrp, soi_price, soi_qty, soi_total, soi_image
    FROM dbo.ShopOrderItems WHERE soi_order = @id ORDER BY soi_id;

    SELECT soe_date, soe_status, soe_title, soe_note
    FROM dbo.ShopOrderEvents WHERE soe_order = @id AND soe_public_yn = 'Y' ORDER BY soe_date, soe_id;
END;
GO

/* ============================== ERP ============================== */

CREATE OR ALTER PROCEDURE dbo.getShopOrders @status VARCHAR(20) = '', @from_date DATE = NULL, @to_date DATE = NULL,
                                           @search NVARCHAR(100) = '', @payment VARCHAR(20) = ''
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @q NVARCHAR(102) = '%' + LTRIM(RTRIM(ISNULL(@search, ''))) + '%';
    SELECT o.so_id, o.so_no, o.so_date, o.so_status, o.so_payment_mode, o.so_payment_status, o.so_total, o.so_item_count,
           o.so_ship_name, o.so_ship_phone, o.so_ship_city, o.so_ship_state, o.so_ship_pincode,
           o.so_awb, o.so_courier_status, o.so_courier_location, o.so_courier_status_date, o.so_courier_error, o.so_expected_date,
           c.sc_name, c.sc_email,
           STUFF((SELECT CONCAT(', ', i.soi_name, CASE WHEN i.soi_qty > 1 THEN CONCAT(N' ×', i.soi_qty) ELSE '' END)
                  FROM dbo.ShopOrderItems i WHERE i.soi_order = o.so_id ORDER BY i.soi_id FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, '') AS items
    FROM dbo.ShopOrders o
    LEFT JOIN dbo.ShopCustomers c ON c.sc_id = o.so_customer
    WHERE (ISNULL(@status, '') = ''
           OR (@status = 'Open' AND o.so_status IN ('Placed', 'Confirmed', 'Ready to Ship'))
           OR (@status = 'In Transit' AND o.so_status IN ('Shipped', 'Out for Delivery'))
           OR (@status = 'Returns' AND o.so_status IN ('RTO', 'Returned'))
           OR (@status = 'Refund Due' AND o.so_payment_status = 'Refund Due')
           OR o.so_status = @status)
      AND (@from_date IS NULL OR o.so_date >= @from_date)
      AND (@to_date IS NULL OR o.so_date < DATEADD(DAY, 1, @to_date))
      AND (ISNULL(@payment, '') = '' OR o.so_payment_mode = @payment)
      AND (@q = '%%' OR o.so_no LIKE @q OR o.so_ship_name LIKE @q OR o.so_ship_phone LIKE @q OR o.so_awb LIKE @q
           OR o.so_ship_pincode LIKE @q OR c.sc_email LIKE @q)
    ORDER BY o.so_id DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getShopOrderCounts
AS
BEGIN
    SET NOCOUNT ON;
    SELECT so_status AS status, COUNT(*) AS cnt FROM dbo.ShopOrders GROUP BY so_status
    UNION ALL
    SELECT 'Refund Due', COUNT(*) FROM dbo.ShopOrders WHERE so_payment_status = 'Refund Due';
END;
GO

/* 3 result sets: order (+ customer), items (+ current stock), full timeline. */
CREATE OR ALTER PROCEDURE dbo.getShopOrder @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT o.*, c.sc_name, c.sc_email, c.sc_phone, c.sc_username,
           (SELECT COUNT(*) FROM dbo.ShopOrders x WHERE x.so_customer = o.so_customer) AS customer_orders
    FROM dbo.ShopOrders o LEFT JOIN dbo.ShopCustomers c ON c.sc_id = o.so_customer
    WHERE o.so_id = @id;

    SELECT i.*, pv.pv_stock AS current_stock
    FROM dbo.ShopOrderItems i LEFT JOIN dbo.ProductVariants pv ON pv.pv_id = i.soi_variant
    WHERE i.soi_order = @id ORDER BY i.soi_id;

    SELECT e.*, u.u_username AS soe_user_name
    FROM dbo.ShopOrderEvents e LEFT JOIN dbo.Users u ON u.u_id = e.soe_user
    WHERE e.soe_order = @id ORDER BY e.soe_date DESC, e.soe_id DESC;
END;
GO

/* Staff moves an order along by hand (Delhivery tracking also moves it automatically). Forward only; RTO / Returned as exits. */
CREATE OR ALTER PROCEDURE dbo.updateShopOrderStatus @id INT, @status VARCHAR(20), @note NVARCHAR(500), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @status NOT IN ('Confirmed', 'Ready to Ship', 'Shipped', 'Out for Delivery', 'Delivered', 'RTO', 'Returned')
    BEGIN SELECT 0 AS id, 'Invalid status' AS message; RETURN; END;
    BEGIN TRAN;
    DECLARE @cur VARCHAR(20);
    SELECT @cur = so_status FROM dbo.ShopOrders WITH (UPDLOCK, HOLDLOCK) WHERE so_id = @id;
    IF @cur IS NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Order not found' AS message; RETURN; END;
    IF @cur IN ('Pending Payment', 'Cancelled', 'Returned') OR @cur = @status
       OR (@status = 'RTO' AND @cur NOT IN ('Shipped', 'Out for Delivery'))
       OR (@status = 'Returned' AND @cur NOT IN ('RTO', 'Shipped', 'Out for Delivery', 'Delivered'))
       OR (@status NOT IN ('RTO', 'Returned') AND (@cur IN ('RTO') OR dbo.fn_shopOrderRank(@status) <= dbo.fn_shopOrderRank(@cur)))
    BEGIN ROLLBACK; SELECT 0 AS id, CONCAT('An order that is "', @cur, '" cannot be changed to "', @status, '"') AS message; RETURN; END;

    UPDATE dbo.ShopOrders
    SET so_status = @status, so_upd_by = @user, so_upd_date = dbo.GetGulfTime(),
        so_delivered_date = CASE WHEN @status = 'Delivered' THEN dbo.GetGulfTime() ELSE so_delivered_date END,
        so_payment_status = CASE WHEN @status = 'Delivered' AND so_payment_status = 'COD' THEN 'Collected' ELSE so_payment_status END
    WHERE so_id = @id;
    IF @status = 'Returned' EXEC dbo.shopRestoreOrderStock @id, 'Return', @user;

    DECLARE @title NVARCHAR(120) = CASE @status WHEN 'Confirmed' THEN N'Order confirmed' WHEN 'Ready to Ship' THEN N'Packed and ready to ship'
        WHEN 'Shipped' THEN N'Shipped' WHEN 'Out for Delivery' THEN N'Out for delivery' WHEN 'Delivered' THEN N'Delivered'
        WHEN 'RTO' THEN N'Delivery failed — returning to us' ELSE N'Returned to the store' END;
    EXEC dbo.shopAddOrderEvent @id, @status, @title, @note, 'Staff', 'Y', @user;
    COMMIT;
    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.cancelShopOrder @id INT, @reason NVARCHAR(300), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(LTRIM(RTRIM(@reason)), '') = '' BEGIN SELECT 0 AS id, 'Please give a reason' AS message; RETURN; END;
    EXEC dbo.shopCancelOrderCore @id, @reason, 'Staff', @user;
END;
GO

CREATE OR ALTER PROCEDURE dbo.addShopOrderNote @id INT, @note NVARCHAR(500), @public CHAR(1), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(LTRIM(RTRIM(@note)), '') = '' BEGIN SELECT 0 AS id, 'Write a note' AS message; RETURN; END;
    IF NOT EXISTS (SELECT 1 FROM dbo.ShopOrders WHERE so_id = @id) BEGIN SELECT 0 AS id, 'Order not found' AS message; RETURN; END;
    DECLARE @pub CHAR(1) = CASE WHEN @public = 'Y' THEN 'Y' ELSE 'N' END;
    DECLARE @title NVARCHAR(120) = CASE WHEN @pub = 'Y' THEN N'Message from Mizara' ELSE N'Staff note' END;
    EXEC dbo.shopAddOrderEvent @id, NULL, @title, @note, 'Staff', @pub, @user;
    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.markShopOrderRefunded @id INT, @note NVARCHAR(500), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.ShopOrders SET so_payment_status = 'Refunded', so_upd_by = @user, so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id AND so_payment_status = 'Refund Due';
    IF @@ROWCOUNT = 0 BEGIN SELECT 0 AS id, 'No refund is due on this order' AS message; RETURN; END;
    EXEC dbo.shopAddOrderEvent @id, NULL, N'Refund completed', @note, 'Staff', 'Y', @user;
    SELECT @id AS id, 'Success' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.updateShopOrderPackage @id INT, @weight INT, @length DECIMAL(6,1), @width DECIMAL(6,1), @height DECIMAL(6,1), @user INT
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@weight, 0) <= 0 OR @weight > 50000 BEGIN SELECT 0 AS id, 'Enter the packed weight in grams' AS message; RETURN; END;
    UPDATE dbo.ShopOrders SET so_weight_g = @weight, so_length_cm = NULLIF(@length, 0), so_width_cm = NULLIF(@width, 0), so_height_cm = NULLIF(@height, 0),
           so_upd_by = @user, so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id AND so_awb IS NULL;
    IF @@ROWCOUNT = 0 BEGIN SELECT 0 AS id, N'The shipment is already created — cancel it to change the parcel' AS message; RETURN; END;
    SELECT @id AS id, 'Success' AS message;
END;
GO

/* ---------- Delhivery ---------- */

-- Orders the worker should send to Delhivery (paid or COD, not cancelled, no AWB yet, fewer than 5 failed tries).
CREATE OR ALTER PROCEDURE dbo.getShopOrdersToPush
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP 20 so_id FROM dbo.ShopOrders
    WHERE so_status IN ('Placed', 'Confirmed') AND so_awb IS NULL AND so_push_attempts < 5
      AND (so_payment_mode = 'COD' OR so_payment_status = 'Paid')
      AND (so_courier_pushed_date IS NULL OR so_courier_pushed_date < DATEADD(MINUTE, -10, dbo.GetGulfTime()))
    ORDER BY so_id;
END;
GO

-- Shipments whose status should be refreshed (not checked in the last 25 minutes).
CREATE OR ALTER PROCEDURE dbo.getShopOrdersToTrack
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP 50 so_id, so_awb FROM dbo.ShopOrders
    WHERE so_awb IS NOT NULL AND so_status IN ('Ready to Ship', 'Shipped', 'Out for Delivery', 'RTO')
      AND (so_tracked_date IS NULL OR so_tracked_date < DATEADD(MINUTE, -25, dbo.GetGulfTime()))
    ORDER BY ISNULL(so_tracked_date, '2000-01-01');
END;
GO

/* Result of sending an order to Delhivery: @awb set = shipment created; else @error is kept (and counted). */
CREATE OR ALTER PROCEDURE dbo.setShopOrderShipment @id INT, @awb VARCHAR(30), @error NVARCHAR(500), @user INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRAN;
    DECLARE @status VARCHAR(20), @oldErr NVARCHAR(500);
    SELECT @status = so_status, @oldErr = so_courier_error FROM dbo.ShopOrders WITH (UPDLOCK, HOLDLOCK) WHERE so_id = @id;
    IF @status IS NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Order not found' AS message; RETURN; END;

    IF NULLIF(LTRIM(RTRIM(@awb)), '') IS NOT NULL
    BEGIN
        UPDATE dbo.ShopOrders
        SET so_courier = 'Delhivery', so_awb = LTRIM(RTRIM(@awb)), so_courier_pushed_date = dbo.GetGulfTime(), so_courier_error = NULL,
            so_courier_status = 'Manifested', so_courier_status_date = dbo.GetGulfTime(), so_tracked_date = NULL,
            so_status = CASE WHEN dbo.fn_shopOrderRank(so_status) BETWEEN 1 AND 2 THEN 'Ready to Ship' ELSE so_status END,
            so_upd_by = @user, so_upd_date = dbo.GetGulfTime()
        WHERE so_id = @id;
        DECLARE @note NVARCHAR(200) = CONCAT(N'Delhivery tracking no. ', LTRIM(RTRIM(@awb)));
        IF dbo.fn_shopOrderRank(@status) BETWEEN 1 AND 2
            EXEC dbo.shopAddOrderEvent @id, 'Ready to Ship', N'Packed and ready to ship', @note, 'Delhivery', 'Y', @user;
        ELSE
            EXEC dbo.shopAddOrderEvent @id, NULL, N'Delhivery shipment created', @note, 'Delhivery', 'Y', @user;
        COMMIT;
        SELECT @id AS id, 'Success' AS message;
        RETURN;
    END;

    UPDATE dbo.ShopOrders
    SET so_courier_error = LEFT(@error, 500), so_push_attempts = so_push_attempts + 1, so_courier_pushed_date = dbo.GetGulfTime(),
        so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id;
    IF ISNULL(@oldErr, '') <> ISNULL(LEFT(@error, 500), '')
        EXEC dbo.shopAddOrderEvent @id, NULL, N'Delhivery did not accept the shipment', @error, 'Delhivery', 'N', @user;
    COMMIT;
    SELECT 0 AS id, ISNULL(@error, 'Delhivery error') AS message;
END;
GO

/* The Delhivery shipment was cancelled at the courier: the order can be shipped again or cancelled. */
CREATE OR ALTER PROCEDURE dbo.clearShopOrderShipment @id INT, @user INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @awb VARCHAR(30) = (SELECT so_awb FROM dbo.ShopOrders WHERE so_id = @id);
    IF @awb IS NULL BEGIN SELECT 0 AS id, 'This order has no shipment' AS message; RETURN; END;
    UPDATE dbo.ShopOrders
    SET so_awb = NULL, so_courier_status = 'Cancelled', so_courier_status_type = 'CN', so_courier_status_date = dbo.GetGulfTime(),
        so_courier_location = NULL, so_courier_instructions = NULL, so_expected_date = NULL, so_push_attempts = 0, so_courier_error = NULL,
        so_courier_pushed_date = dbo.GetGulfTime(),   -- the auto worker waits 10 minutes before trying again
        so_status = CASE WHEN so_status = 'Ready to Ship' THEN 'Confirmed' ELSE so_status END,
        so_upd_by = @user, so_upd_date = dbo.GetGulfTime()
    WHERE so_id = @id;
    DECLARE @note NVARCHAR(200) = CONCAT(N'AWB ', @awb);
    EXEC dbo.shopAddOrderEvent @id, NULL, N'Delhivery shipment cancelled', @note, 'Staff', 'N', @user;
    SELECT @id AS id, 'Success' AS message;
END;
GO

/* Latest Delhivery scan. @new_status is the order status it means (NULL = no change, e.g. "Manifested"). Moves forward only. */
CREATE OR ALTER PROCEDURE dbo.updateShopOrderTracking @id INT, @new_status VARCHAR(20), @cstatus NVARCHAR(60), @ctype VARCHAR(5),
                                                     @cdate DATETIME, @location NVARCHAR(100), @instructions NVARCHAR(300), @expected DATETIME
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRAN;
    DECLARE @cur VARCHAR(20), @oldC NVARCHAR(60), @oldLoc NVARCHAR(100);
    SELECT @cur = so_status, @oldC = so_courier_status, @oldLoc = so_courier_location FROM dbo.ShopOrders WITH (UPDLOCK, HOLDLOCK) WHERE so_id = @id;
    IF @cur IS NULL BEGIN ROLLBACK; SELECT 0 AS id, 'Order not found' AS message; RETURN; END;

    UPDATE dbo.ShopOrders
    SET so_courier_status = ISNULL(NULLIF(@cstatus, ''), so_courier_status), so_courier_status_type = ISNULL(NULLIF(@ctype, ''), so_courier_status_type),
        so_courier_status_date = ISNULL(@cdate, so_courier_status_date), so_courier_location = ISNULL(NULLIF(@location, ''), so_courier_location),
        so_courier_instructions = NULLIF(@instructions, ''), so_expected_date = ISNULL(@expected, so_expected_date), so_tracked_date = dbo.GetGulfTime()
    WHERE so_id = @id;

    DECLARE @move BIT = 0;
    IF @new_status IS NOT NULL AND @new_status <> @cur AND @cur NOT IN ('Cancelled', 'Returned', 'Pending Payment')
        SET @move = CASE
            WHEN @new_status = 'RTO' AND @cur IN ('Ready to Ship', 'Shipped', 'Out for Delivery') THEN 1
            WHEN @new_status = 'Returned' AND @cur IN ('RTO', 'Ready to Ship', 'Shipped', 'Out for Delivery') THEN 1
            WHEN @new_status NOT IN ('RTO', 'Returned') AND @cur <> 'RTO' AND dbo.fn_shopOrderRank(@new_status) > dbo.fn_shopOrderRank(@cur) THEN 1
            ELSE 0 END;

    IF @move = 1
    BEGIN
        UPDATE dbo.ShopOrders
        SET so_status = @new_status,
            so_delivered_date = CASE WHEN @new_status = 'Delivered' THEN ISNULL(@cdate, dbo.GetGulfTime()) ELSE so_delivered_date END,
            so_payment_status = CASE WHEN @new_status = 'Delivered' AND so_payment_status = 'COD' THEN 'Collected' ELSE so_payment_status END,
            so_upd_date = dbo.GetGulfTime()
        WHERE so_id = @id;
        IF @new_status = 'Returned' EXEC dbo.shopRestoreOrderStock @id, 'Return', NULL;
        DECLARE @title NVARCHAR(120) = CASE @new_status WHEN 'Shipped' THEN N'Shipped' WHEN 'Out for Delivery' THEN N'Out for delivery'
            WHEN 'Delivered' THEN N'Delivered' WHEN 'RTO' THEN N'Delivery failed — returning to us' WHEN 'Returned' THEN N'Returned to the store'
            ELSE @new_status END;
        DECLARE @note NVARCHAR(500) = NULLIF(CONCAT_WS(N' · ', NULLIF(@location, ''), NULLIF(@instructions, '')), '');
        INSERT INTO dbo.ShopOrderEvents (soe_order, soe_date, soe_status, soe_title, soe_note, soe_source, soe_public_yn)
        VALUES (@id, ISNULL(@cdate, dbo.GetGulfTime()), @new_status, @title, @note, 'Delhivery', 'Y');
    END
    ELSE IF ISNULL(@cstatus, '') <> '' AND (ISNULL(@oldC, '') <> @cstatus OR ISNULL(@oldLoc, '') <> ISNULL(@location, ''))
    BEGIN   -- courier moved the parcel without changing the order status: keep it in the staff timeline
        DECLARE @n2 NVARCHAR(500) = NULLIF(CONCAT_WS(N' · ', NULLIF(@location, ''), NULLIF(@instructions, '')), '');
        DECLARE @t2 NVARCHAR(120) = CONCAT(N'Delhivery: ', @cstatus);
        INSERT INTO dbo.ShopOrderEvents (soe_order, soe_date, soe_status, soe_title, soe_note, soe_source, soe_public_yn)
        VALUES (@id, ISNULL(@cdate, dbo.GetGulfTime()), NULL, @t2, @n2, 'Delhivery', 'N');
    END;
    COMMIT;
    SELECT @id AS id, CASE WHEN @move = 1 THEN @new_status ELSE 'No change' END AS message;
END;
GO

/* ============================== Menu: Online Shop > Orders (Admin role 1) ============================== */
DECLARE @menuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Online Shop' AND m_parrent = 0 AND m_type = 'Menu');
IF @menuId IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Online Shop', '', 'fa-shopping-cart', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @menuId = CAST(SCOPE_IDENTITY() AS INT);
END;
IF NOT EXISTS (SELECT 1 FROM dbo.RoleMenu WHERE rm_role = 1 AND rm_menu = @menuId)
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date) VALUES (1, @menuId, 1, dbo.GetGulfTime());

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'shop-orders')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Orders', 'shop-orders', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
WHERE m.m_link = 'shop-orders' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO
