// Offline ERP (Qbizo) reports — runs in the Electron main process only.
//
// The Qbizo database (SQL Server on the shop network, e.g. 192.168.30.23 / MIZARA) can only be reached from a PC
// in the shop, so the ERP's "Qbizo Reports" page asks the desktop app for data through window.mizaraDesktop.qbizo.
// Safety rules:
//  * The web page can only ask for a NAMED report with typed parameters (dates, numbers). It never sends SQL.
//  * Every query is a read-only SELECT, run at READ UNCOMMITTED so a report can never block billing at the counter.
//  * The connection (server, database, login, password) is entered in a local settings window, never in the web page,
//    and the password is encrypted with Windows DPAPI (Electron safeStorage) in %APPDATA%\mizara-erp-desktop\qbizo.json.
//  * Only the MIZARA database is used — never MIZARA_TEST.
// Qbizo facts used below: a bill is a SalesHeader row with IsActive = 1 AND IsDeleted = 0 (editing a bill keeps the old
// version as IsActive = 0 with the same VoucherNumber); lines in SalesDetails (ItemCode = ItemMaster.ItemID, Profit per line);
// returns in SalesReturnHeader; payment split in PaymentDetails → PaymentMethods (TypeID 1 = cash, others = bank / UPI / card).
const { app, safeStorage } = require('electron');
const path = require('path');
const fs = require('fs');
const sql = require('mssql');

const cfgFile = () => path.join(app.getPath('userData'), 'qbizo.json');

function readConfig() {
  try { return JSON.parse(fs.readFileSync(cfgFile(), 'utf8')); } catch { return null; }
}

function decryptPassword(cfg) {
  if (!cfg?.password) return '';
  try { return safeStorage.decryptString(Buffer.from(cfg.password, 'base64')); } catch { return ''; }
}

/** Public view of the settings: never the password. */
function status() {
  const c = readConfig();
  return c ? { configured: !!(c.server && c.database && c.user && c.password), server: c.server, port: c.port || 1433, database: c.database, user: c.user }
           : { configured: false };
}

function connectionOptions(c, password) {
  return {
    server: c.server, port: Number(c.port) || 1433, database: c.database, user: c.user, password,
    options: { encrypt: false, trustServerCertificate: true, readOnlyIntent: true, appName: 'Mizara ERP Desktop (reports, read-only)' },
    connectionTimeout: 8000, requestTimeout: 45000,
    pool: { max: 3, min: 0, idleTimeoutMillis: 60000 },
  };
}

let pool = null;
async function getPool() {
  if (pool?.connected) return pool;
  const c = readConfig();
  if (!c?.server) throw new Error('NOT_CONFIGURED');
  pool = await new sql.ConnectionPool(connectionOptions(c, decryptPassword(c))).connect();
  return pool;
}
async function resetPool() { try { await pool?.close(); } catch { /* ignore */ } pool = null; }

/** Tests a connection (settings window). `password` empty = keep the saved one. */
async function testConnection(c) {
  const password = c.password || decryptPassword(readConfig());
  const p = await new sql.ConnectionPool(connectionOptions(c, password)).connect();
  try {
    const r = await p.request().query(`SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
      SELECT DB_NAME() AS db, (SELECT COUNT(*) FROM dbo.SalesHeader WHERE IsActive = 1 AND IsDeleted = 0) AS bills,
             (SELECT CONVERT(VARCHAR(16), MAX(TransactionDate), 120) FROM dbo.SalesHeader) AS last_bill`);
    return r.recordset[0];
  } finally { await p.close(); }
}

function saveConfig(c) {
  const old = readConfig() || {};
  const next = { server: String(c.server || '').trim(), port: Number(c.port) || 1433, database: String(c.database || '').trim(), user: String(c.user || '').trim() };
  if (c.password) {
    if (!safeStorage.isEncryptionAvailable()) throw new Error('Windows encryption is not available — cannot store the password safely');
    next.password = safeStorage.encryptString(String(c.password)).toString('base64');
  } else next.password = old.password;
  fs.writeFileSync(cfgFile(), JSON.stringify(next, null, 2));
  return resetPool();
}

// ───────────────────────── reports ─────────────────────────
const ISO = /^\d{4}-\d{2}-\d{2}$/;
function dateParam(v, name) {
  if (!ISO.test(String(v || ''))) throw new Error(`Invalid ${name}`);
  const d = new Date(v + 'T00:00:00Z');
  if (isNaN(d)) throw new Error(`Invalid ${name}`);
  return d;
}
function range(p) {
  const from = dateParam(p.from, 'from date'), to = dateParam(p.to, 'to date');
  if (to < from) throw new Error('"To" date is before "From" date');
  if ((to - from) / 86400000 > 800) throw new Error('Choose at most about 2 years');
  return { from, to };
}
const int = (v, min, max, def) => { const n = parseInt(v, 10); return isNaN(n) ? def : Math.min(max, Math.max(min, n)); };

const RU = 'SET NOCOUNT ON; SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;';
// active bills in [@from, @to]
const S = `s AS (SELECT * FROM dbo.SalesHeader WHERE IsActive = 1 AND IsDeleted = 0 AND TransactionDate >= @from AND TransactionDate < DATEADD(DAY, 1, @to))`;
const R = `r AS (SELECT * FROM dbo.SalesReturnHeader WHERE IsActive = 1 AND IsDeleted = 0 AND TransactionDate >= @from AND TransactionDate < DATEADD(DAY, 1, @to))`;

const REPORTS = {
  /** KPI cards for a period. */
  summary: {
    params: range,
    sql: `${RU}
      ;WITH ${S}, ${R}
      SELECT (SELECT COUNT(*) FROM s) AS bills,
             (SELECT ISNULL(SUM(GrandTotal), 0) FROM s) AS sales,
             (SELECT ISNULL(SUM(d.Quantity), 0) FROM s JOIN dbo.SalesDetails d ON d.TransactionID = s.TransactionID) AS qty,
             (SELECT ISNULL(SUM(TotalDiscount), 0) FROM s) AS discount,
             (SELECT ISNULL(SUM(TotalTax), 0) FROM s) AS tax,
             (SELECT ISNULL(SUM(d.Profit), 0) FROM s JOIN dbo.SalesDetails d ON d.TransactionID = s.TransactionID) AS profit,
             (SELECT ISNULL(SUM(d.NetTotal), 0) FROM s JOIN dbo.SalesDetails d ON d.TransactionID = s.TransactionID) AS line_sales,
             (SELECT COUNT(*) FROM r) AS return_bills,
             (SELECT ISNULL(SUM(GrandTotal), 0) FROM r) AS returns,
             (SELECT ISNULL(SUM(CASE WHEN pm.TypeID = 1 THEN pd.Amount ELSE 0 END), 0) FROM s JOIN dbo.PaymentDetails pd ON pd.InvoiceTransactionID = s.TransactionID
                LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID) AS cash,
             (SELECT ISNULL(SUM(CASE WHEN pm.TypeID = 1 THEN 0 ELSE pd.Amount END), 0) FROM s JOIN dbo.PaymentDetails pd ON pd.InvoiceTransactionID = s.TransactionID
                LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID) AS bank,
             (SELECT COUNT(DISTINCT CAST(TransactionDate AS DATE)) FROM s) AS days_with_sales,
             (SELECT CONVERT(VARCHAR(16), MAX(TransactionDate), 120) FROM dbo.SalesHeader WHERE IsActive = 1 AND IsDeleted = 0) AS last_bill`,
  },

  /** One row per day: bills, sales, returns, net, profit, cash / bank. */
  daily: {
    params: range,
    sql: `${RU}
      ;WITH ${S}, ${R},
      a AS (SELECT CAST(TransactionDate AS DATE) AS d, COUNT(*) AS bills, SUM(GrandTotal) AS sales,
                   SUM(TotalDiscount) AS discount, SUM(TotalTax) AS tax FROM s GROUP BY CAST(TransactionDate AS DATE)),
      p AS (SELECT CAST(s.TransactionDate AS DATE) AS d, SUM(x.Profit) AS profit, SUM(x.Quantity) AS qty FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
            GROUP BY CAST(s.TransactionDate AS DATE)),
      m AS (SELECT CAST(s.TransactionDate AS DATE) AS d, SUM(CASE WHEN pm.TypeID = 1 THEN pd.Amount ELSE 0 END) AS cash,
                   SUM(CASE WHEN pm.TypeID = 1 THEN 0 ELSE pd.Amount END) AS bank
            FROM s JOIN dbo.PaymentDetails pd ON pd.InvoiceTransactionID = s.TransactionID LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
            GROUP BY CAST(s.TransactionDate AS DATE)),
      rt AS (SELECT CAST(TransactionDate AS DATE) AS d, COUNT(*) AS return_bills, SUM(GrandTotal) AS returns FROM r GROUP BY CAST(TransactionDate AS DATE)),
      dd AS (SELECT d FROM a UNION SELECT d FROM rt)
      SELECT CONVERT(CHAR(10), dd.d, 120) AS day, DATENAME(WEEKDAY, dd.d) AS weekday,
             ISNULL(a.bills, 0) AS bills, ISNULL(p.qty, 0) AS qty, ISNULL(a.sales, 0) AS sales, ISNULL(a.discount, 0) AS discount, ISNULL(a.tax, 0) AS tax,
             ISNULL(rt.return_bills, 0) AS return_bills, ISNULL(rt.returns, 0) AS returns, ISNULL(a.sales, 0) - ISNULL(rt.returns, 0) AS net_sales,
             ISNULL(p.profit, 0) AS profit, ISNULL(m.cash, 0) AS cash, ISNULL(m.bank, 0) AS bank
      FROM dd LEFT JOIN a ON a.d = dd.d LEFT JOIN p ON p.d = dd.d LEFT JOIN m ON m.d = dd.d LEFT JOIN rt ON rt.d = dd.d
      ORDER BY dd.d`,
  },

  /** One row per month for the last N months up to @to. */
  monthly: {
    params: p => {
      const to = dateParam(p.to, 'to date');
      const months = int(p.months, 1, 36, 12);
      const from = new Date(Date.UTC(to.getUTCFullYear(), to.getUTCMonth() - (months - 1), 1));
      return { from, to };
    },
    sql: `${RU}
      ;WITH ${S}, ${R},
      a AS (SELECT CONVERT(CHAR(7), TransactionDate, 120) AS m, COUNT(*) AS bills, SUM(GrandTotal) AS sales,
                   SUM(TotalDiscount) AS discount, COUNT(DISTINCT CAST(TransactionDate AS DATE)) AS days FROM s GROUP BY CONVERT(CHAR(7), TransactionDate, 120)),
      p AS (SELECT CONVERT(CHAR(7), s.TransactionDate, 120) AS m, SUM(x.Profit) AS profit, SUM(x.Quantity) AS qty FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
            GROUP BY CONVERT(CHAR(7), s.TransactionDate, 120)),
      rt AS (SELECT CONVERT(CHAR(7), TransactionDate, 120) AS m, SUM(GrandTotal) AS returns FROM r GROUP BY CONVERT(CHAR(7), TransactionDate, 120)),
      mm AS (SELECT m FROM a UNION SELECT m FROM rt)
      SELECT mm.m AS month, ISNULL(a.bills, 0) AS bills, ISNULL(p.qty, 0) AS qty, ISNULL(a.sales, 0) AS sales, ISNULL(a.discount, 0) AS discount,
             ISNULL(rt.returns, 0) AS returns, ISNULL(a.sales, 0) - ISNULL(rt.returns, 0) AS net_sales, ISNULL(p.profit, 0) AS profit, ISNULL(a.days, 0) AS days
      FROM mm LEFT JOIN a ON a.m = mm.m LEFT JOIN p ON p.m = mm.m LEFT JOIN rt ON rt.m = mm.m
      ORDER BY mm.m`,
  },

  /** Busy hours and weekdays (Monday = 0). */
  pattern: {
    params: range,
    sql: `${RU}
      ;WITH ${S}
      SELECT DATEPART(HOUR, TransactionDate) AS hour, COUNT(*) AS bills, SUM(GrandTotal) AS sales FROM s GROUP BY DATEPART(HOUR, TransactionDate) ORDER BY hour;
      ;WITH ${S}
      SELECT (DATEPART(WEEKDAY, TransactionDate) + @@DATEFIRST - 2) % 7 AS wd, COUNT(*) AS bills, SUM(GrandTotal) AS sales,
             COUNT(DISTINCT CAST(TransactionDate AS DATE)) AS days
      FROM s GROUP BY (DATEPART(WEEKDAY, TransactionDate) + @@DATEFIRST - 2) % 7 ORDER BY wd`,
  },

  /** Best sellers. */
  topItems: {
    params: p => ({ ...range(p), limit: int(p.limit, 5, 500, 50) }),
    sql: `${RU}
      ;WITH ${S}
      SELECT TOP (@limit) x.ItemCode AS item_id, MAX(im.ItemCode) AS code, ISNULL(MAX(im.ItemName), MAX(x.ItemDescription)) AS item,
             MAX(pg.GroupName) AS item_group, MAX(pc.CategoryName) AS category,
             SUM(x.Quantity) AS qty, SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit, COUNT(DISTINCT x.TransactionID) AS bills
      FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      GROUP BY x.ItemCode ORDER BY SUM(x.NetTotal) DESC`,
  },

  /** Sales by category and product group. */
  groups: {
    params: range,
    sql: `${RU}
      ;WITH ${S}
      SELECT ISNULL(pc.CategoryName, 'Other') AS category, ISNULL(pg.GroupName, 'Other') AS item_group,
             SUM(x.Quantity) AS qty, SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit, COUNT(DISTINCT x.TransactionID) AS bills
      FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      GROUP BY pc.CategoryName, pg.GroupName ORDER BY sales DESC`,
  },

  /** Payment methods. */
  payments: {
    params: range,
    sql: `${RU}
      ;WITH ${S}
      SELECT ISNULL(pm.Name, 'Other') AS method, CASE WHEN pm.TypeID = 1 THEN 'Cash' ELSE 'Bank / UPI / Card' END AS kind,
             COUNT(DISTINCT pd.InvoiceTransactionID) AS bills, SUM(pd.Amount) AS amount
      FROM s JOIN dbo.PaymentDetails pd ON pd.InvoiceTransactionID = s.TransactionID
      LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
      GROUP BY pm.Name, pm.TypeID ORDER BY amount DESC`,
  },

  /** Every active item: price-list margin (base-unit price of the latest batch), stock in hand (WarehouseStocks),
   *  and what it really sold for in the period (after discounts). GP % = profit / selling price. Same as the server. */
  margins: {
    params: range,
    sql: `${RU}
      ;WITH ${S},
      sd AS (SELECT x.ItemCode AS item_id, SUM(x.Quantity) AS qty, SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit
             FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID GROUP BY x.ItemCode),
      st AS (SELECT b.ItemID, SUM(ws.Stock) AS stock FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID
             WHERE b.IsDeleted = 0 GROUP BY b.ItemID)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pg.GroupName AS item_group, pc.CategoryName AS category,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price,
             CAST(NULLIF(pr.MRP, 0) AS DECIMAL(18,2)) AS mrp,
             CAST(pr.SalesPrice - pr.PurchasePrice AS DECIMAL(18,2)) AS unit_profit,
             CAST(CASE WHEN pr.SalesPrice > 0 AND pr.PurchasePrice > 0 THEN (pr.SalesPrice - pr.PurchasePrice) * 100 / pr.SalesPrice END AS DECIMAL(9,2)) AS gp_pct,
             CAST(CASE WHEN pr.PurchasePrice > 0 THEN (pr.SalesPrice - pr.PurchasePrice) * 100 / pr.PurchasePrice END AS DECIMAL(9,2)) AS markup_pct,
             CAST(ISNULL(st.stock, 0) AS DECIMAL(18,3)) AS stock,
             CAST(ISNULL(st.stock, 0) * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS stock_cost,
             CAST(ISNULL(st.stock, 0) * ISNULL(pr.SalesPrice, 0) AS DECIMAL(18,2)) AS stock_value,
             CAST(ISNULL(sd.qty, 0) AS DECIMAL(18,3)) AS sold_qty, CAST(ISNULL(sd.sales, 0) AS DECIMAL(18,2)) AS sold_sales,
             CAST(ISNULL(sd.profit, 0) AS DECIMAL(18,2)) AS sold_profit,
             CAST(CASE WHEN sd.sales > 0 THEN sd.profit * 100 / sd.sales END AS DECIMAL(9,2)) AS sold_gp_pct
      FROM dbo.ItemMaster im
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice, p.MRP FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      LEFT JOIN st ON st.ItemID = im.ItemID
      LEFT JOIN sd ON sd.item_id = im.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      WHERE im.IsActive = 1 AND im.IsDeleted = 0
      ORDER BY CASE WHEN pr.PurchasePrice > 0 AND pr.SalesPrice > 0 THEN 0 ELSE 1 END, (pr.SalesPrice - pr.PurchasePrice) / NULLIF(pr.SalesPrice, 0), im.ItemName`,
  },

  /** Customers (Persons, PersonType 1; 2 = suppliers) with phone and their bills. Same as the server. */
  customers: {
    params: () => ({}),
    sql: `${RU}
      SELECT p.PersonID AS id, p.PersonCode AS code, LTRIM(RTRIM(p.PersonName)) AS name,
             COALESCE(NULLIF(LTRIM(RTRIM(p.Mobile)), ''), NULLIF(LTRIM(RTRIM(p.Phone)), ''), NULLIF(LTRIM(RTRIM(p.ContactPhone)), ''), NULLIF(LTRIM(RTRIM(p.WorkPhone)), '')) AS phone,
             NULLIF(LTRIM(RTRIM(ISNULL(p.Address, ''))), '') AS address, NULLIF(LTRIM(RTRIM(ISNULL(p.Email, ''))), '') AS email,
             CONVERT(CHAR(10), p.CreatedDate, 120) AS created,
             ISNULL(b.bills, 0) AS bills, CAST(ISNULL(b.spent, 0) AS DECIMAL(18,2)) AS spent, b.first_visit, b.last_visit
      FROM dbo.Persons p
      OUTER APPLY (SELECT COUNT(*) AS bills, SUM(s.GrandTotal) AS spent,
                          CONVERT(CHAR(10), MIN(s.TransactionDate), 120) AS first_visit, CONVERT(CHAR(10), MAX(s.TransactionDate), 120) AS last_visit
                   FROM dbo.SalesHeader s WHERE s.LedgerID = p.LedgerID AND s.IsActive = 1 AND s.IsDeleted = 0) b
      WHERE p.PersonType = 1 AND ISNULL(p.IsDeleted, 0) = 0 AND ISNULL(p.IsActive, 1) = 1 AND p.PersonName <> 'General Customer'
      ORDER BY CASE WHEN b.last_visit IS NULL THEN 1 ELSE 0 END, b.last_visit DESC, p.CreatedDate DESC`,
  },

  /** Stock ageing per item (FIFO on StockMovement stock-in rows; opening stock aged from item creation). Same as the server. */
  ageing: {
    params: () => ({}),
    sql: `${RU}
      ;WITH st AS (SELECT b.ItemID, SUM(ws.Stock) AS stock FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID HAVING SUM(ws.Stock) > 0),
      inb AS (SELECT m.ItemID, CAST(m.TransactionDate AS DATE) AS d, m.BaseQuantity AS q,
                     SUM(m.BaseQuantity) OVER (PARTITION BY m.ItemID ORDER BY m.TransactionDate DESC, m.TransactionID DESC, m.RowIndex DESC ROWS UNBOUNDED PRECEDING) AS cum
              FROM dbo.StockMovement m JOIN st ON st.ItemID = m.ItemID
              WHERE ISNULL(m.IsDeleted, 0) = 0 AND m.TransactionType IN (1, 3) AND m.BaseQuantity > 0),
      alloc AS (SELECT i.ItemID, DATEDIFF(DAY, i.d, @today) AS age, i.d,
                       CASE WHEN i.cum <= st.stock THEN i.q WHEN i.cum - i.q < st.stock THEN st.stock - (i.cum - i.q) ELSE 0 END AS q
                FROM inb i JOIN st ON st.ItemID = i.ItemID),
      rest AS (SELECT st.ItemID, st.stock - ISNULL((SELECT SUM(x.q) FROM alloc x WHERE x.ItemID = st.ItemID), 0) AS q FROM st),
      ag AS (SELECT ItemID, age, d, q FROM alloc WHERE q > 0
             UNION ALL
             SELECT r.ItemID, DATEDIFF(DAY, im.CreatedDate, @today), CAST(im.CreatedDate AS DATE), r.q FROM rest r JOIN dbo.ItemMaster im ON im.ItemID = r.ItemID WHERE r.q > 0.0001),
      a AS (SELECT ItemID, SUM(CASE WHEN age <= 30 THEN q ELSE 0 END) AS d30, SUM(CASE WHEN age BETWEEN 31 AND 60 THEN q ELSE 0 END) AS d60,
                   SUM(CASE WHEN age BETWEEN 61 AND 90 THEN q ELSE 0 END) AS d90, SUM(CASE WHEN age BETWEEN 91 AND 180 THEN q ELSE 0 END) AS d180,
                   SUM(CASE WHEN age > 180 THEN q ELSE 0 END) AS d181, SUM(q * age) / NULLIF(SUM(q), 0) AS avg_age, MIN(d) AS oldest
            FROM ag GROUP BY ItemID),
      mv AS (SELECT ItemID, MAX(CASE WHEN VoucherType = 1 THEN TransactionDate END) AS last_sale,
                    MAX(CASE WHEN VoucherType = 2 THEN TransactionDate END) AS last_purchase,
                    SUM(CASE WHEN VoucherType = 1 AND TransactionDate >= DATEADD(DAY, -29, @today) THEN BaseQuantity ELSE 0 END) AS sold30,
                    SUM(CASE WHEN VoucherType = 1 THEN BaseQuantity ELSE 0 END) AS sold_total
             FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 GROUP BY ItemID)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pg.GroupName AS item_group, pc.CategoryName AS category,
             CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price, CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price,
             CAST(st.stock AS DECIMAL(18,3)) AS stock, CAST(st.stock * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS stock_cost,
             CAST(a.d30 AS DECIMAL(18,3)) AS d30, CAST(a.d60 AS DECIMAL(18,3)) AS d60, CAST(a.d90 AS DECIMAL(18,3)) AS d90,
             CAST(a.d180 AS DECIMAL(18,3)) AS d180, CAST(a.d181 AS DECIMAL(18,3)) AS d181,
             CAST(a.d30 * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS v30, CAST(a.d60 * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS v60,
             CAST(a.d90 * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS v90, CAST(a.d180 * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS v180,
             CAST(a.d181 * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS v181,
             CAST(ROUND(a.avg_age, 0) AS INT) AS avg_age, CONVERT(CHAR(10), a.oldest, 120) AS oldest,
             CONVERT(CHAR(10), mv.last_purchase, 120) AS last_purchase, CONVERT(CHAR(10), mv.last_sale, 120) AS last_sale,
             DATEDIFF(DAY, ISNULL(CAST(mv.last_sale AS DATE), a.oldest), @today) AS days_no_sale,
             CAST(ISNULL(mv.sold30, 0) AS DECIMAL(18,3)) AS sold30, CAST(ISNULL(mv.sold_total, 0) AS DECIMAL(18,3)) AS sold_total,
             CAST(CASE WHEN mv.sold30 > 0 THEN st.stock * 30 / mv.sold30 END AS DECIMAL(18,0)) AS days_cover
      FROM st
      JOIN a ON a.ItemID = st.ItemID
      JOIN dbo.ItemMaster im ON im.ItemID = st.ItemID
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      LEFT JOIN mv ON mv.ItemID = st.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      ORDER BY a.avg_age DESC, stock_cost DESC`,
  },

  /** Purchase forecast (average daily sales over the last @days, days the stock lasts, last supplier). Same as the server. */
  forecast: {
    params: p => ({ days: int(p.days, 7, 180, 30) }),
    sql: `${RU}
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      DECLARE @start DATE = DATEADD(DAY, 1 - @days, @today);
      DECLARE @firstSale DATE = (SELECT CAST(MIN(TransactionDate) AS DATE) FROM dbo.StockMovement WHERE VoucherType = 1 AND ISNULL(IsDeleted, 0) = 0);
      DECLARE @effStart DATE = CASE WHEN @firstSale > @start THEN @firstSale ELSE @start END;
      DECLARE @effDays INT = DATEDIFF(DAY, @effStart, @today) + 1;
      ;WITH st AS (SELECT b.ItemID, SUM(ws.Stock) AS stock FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID),
      sw AS (SELECT ItemID, SUM(CASE WHEN VoucherType = 1 THEN BaseQuantity WHEN VoucherType = 3 THEN -BaseQuantity ELSE 0 END) AS sold,
                    COUNT(DISTINCT CASE WHEN VoucherType = 1 THEN CAST(TransactionDate AS DATE) END) AS sale_days
             FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 AND VoucherType IN (1, 3) AND TransactionDate >= @effStart AND TransactionDate < DATEADD(DAY, 1, @today)
             GROUP BY ItemID),
      ls AS (SELECT ItemID, MAX(CASE WHEN VoucherType = 1 THEN TransactionDate END) AS last_sale FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 GROUP BY ItemID),
      lp AS (SELECT ItemID, TransactionDate, BaseQuantity, LedgerID,
                    ROW_NUMBER() OVER (PARTITION BY ItemID ORDER BY TransactionDate DESC, TransactionID DESC) AS rn
             FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 AND VoucherType = 2)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pg.GroupName AS item_group, pc.CategoryName AS category,
             CAST(ISNULL(st.stock, 0) AS DECIMAL(18,3)) AS stock,
             CAST(ISNULL(sw.sold, 0) AS DECIMAL(18,3)) AS sold, ISNULL(sw.sale_days, 0) AS sale_days, @effDays AS period_days,
             CAST(ISNULL(sw.sold, 0) / @effDays AS DECIMAL(18,3)) AS avg_daily,
             CAST(CASE WHEN sw.sold > 0 THEN CASE WHEN ISNULL(st.stock, 0) <= 0 THEN 0 ELSE st.stock * @effDays / sw.sold END END AS DECIMAL(18,1)) AS days_left,
             CONVERT(CHAR(10), CASE WHEN sw.sold > 0 AND ISNULL(st.stock, 0) <= 0 THEN @today WHEN sw.sold > 0
                                    THEN DATEADD(DAY, CAST(FLOOR(st.stock * @effDays / sw.sold) AS INT), @today) END, 120) AS runout_date,
             CONVERT(CHAR(10), ls.last_sale, 120) AS last_sale,
             CONVERT(CHAR(10), lp.TransactionDate, 120) AS last_purchase, CAST(lp.BaseQuantity AS DECIMAL(18,3)) AS last_purchase_qty,
             NULLIF(LTRIM(RTRIM(sup.PersonName)), '') AS supplier,
             CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price, CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price
      FROM dbo.ItemMaster im
      LEFT JOIN st ON st.ItemID = im.ItemID
      LEFT JOIN sw ON sw.ItemID = im.ItemID
      LEFT JOIN ls ON ls.ItemID = im.ItemID
      LEFT JOIN lp ON lp.ItemID = im.ItemID AND lp.rn = 1
      LEFT JOIN dbo.Persons sup ON sup.LedgerID = lp.LedgerID
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      WHERE im.IsActive = 1 AND im.IsDeleted = 0
      ORDER BY CASE WHEN sw.sold > 0 THEN 0 ELSE 1 END, CASE WHEN ISNULL(st.stock, 0) <= 0 THEN 0 ELSE st.stock * @effDays / NULLIF(sw.sold, 0) END, sw.sold DESC, im.ItemName`,
  },

  /** Bills of one day (drill-down). */
  bills: {
    params: p => { const d = dateParam(p.day, 'day'); return { from: d, to: d }; },
    sql: `${RU}
      ;WITH ${S}
      SELECT s.TransactionID AS id, s.VoucherNumber AS bill_no, CONVERT(CHAR(5), s.TransactionDate, 108) AS time,
             (SELECT SUM(x.Quantity) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS qty, s.TotalDiscount AS discount, s.TotalTax AS tax, s.GrandTotal AS total,
             (SELECT SUM(x.Profit) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS profit,
             (SELECT COUNT(*) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS lines,
             STUFF((SELECT DISTINCT ', ' + ISNULL(pm.Name, 'Other') FROM dbo.PaymentDetails pd LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
                    WHERE pd.InvoiceTransactionID = s.TransactionID FOR XML PATH('')), 1, 2, '') AS paid_by,
             NULLIF(LTRIM(RTRIM(ISNULL(s.PartyName, ''))), '') AS customer, NULLIF(LTRIM(RTRIM(ISNULL(s.PartyMobile, ''))), '') AS mobile
      FROM s ORDER BY s.TransactionDate`,
  },

  /** Lines of one bill. */
  billItems: {
    params: p => ({ id: int(p.id, 1, 2147483647, 0) }),
    sql: `${RU}
      SELECT x.SlNo AS sl, ISNULL(im.ItemName, x.ItemDescription) AS item, im.ItemCode AS code, x.Quantity AS qty, x.UnitPrice AS price,
             x.Discount AS discount, x.NetTotal AS total, x.Profit AS profit, pg.GroupName AS item_group
      FROM dbo.SalesDetails x
      JOIN dbo.SalesHeader h ON h.TransactionID = x.TransactionID AND h.IsActive = 1 AND h.IsDeleted = 0
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      WHERE x.TransactionID = @id ORDER BY x.SlNo, x.TransactionDetailID`,
  },
};

/** Runs a named report. Returns { ok, sets: [rows[], …] } or { ok: false, code, message }. */
async function runReport(name, params) {
  const def = Object.prototype.hasOwnProperty.call(REPORTS, name) ? REPORTS[name] : null;
  if (!def) return { ok: false, code: 'BAD_REPORT', message: 'Unknown report' };
  let args;
  try { args = def.params(params || {}); } catch (e) { return { ok: false, code: 'BAD_PARAMS', message: e.message }; }
  try {
    const p = await getPool();
    const req = p.request();
    if (args.from) req.input('from', sql.Date, args.from);
    if (args.to) req.input('to', sql.Date, args.to);
    if (args.limit != null) req.input('limit', sql.Int, args.limit);
    if (args.id != null) req.input('id', sql.BigInt, args.id);
    if (args.days != null) req.input('days', sql.Int, args.days);
    const r = await req.query(def.sql);
    return { ok: true, sets: r.recordsets.map(set => set.map(row => ({ ...row }))) };
  } catch (e) {
    if (e.message === 'NOT_CONFIGURED') return { ok: false, code: 'NOT_CONFIGURED', message: 'Set up the Qbizo connection first' };
    await resetPool();
    const offline = /ETIMEOUT|ESOCKET|ECONNREFUSED|ENOTFOUND|Failed to connect/i.test(`${e.code} ${e.message}`);
    return { ok: false, code: offline ? 'OFFLINE' : 'ERROR',
             message: offline ? 'Cannot reach the Qbizo server. This PC must be on the shop network.' : 'Qbizo: ' + e.message };
  }
}

module.exports = { status, testConnection, saveConfig, runReport, resetPool, REPORT_NAMES: Object.keys(REPORTS) };
