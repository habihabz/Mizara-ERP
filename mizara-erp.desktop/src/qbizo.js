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

// Sales by category / group / brand: the period plus split total / day / week / month (days 0..3); same as SalesMix in QbizoRepository.cs.
function mixParams(p) {
  const a = range(p);
  a.days = { day: 1, week: 2, month: 3 }[p.split] || 0;
  if (a.days === 1 && (a.to - a.from) / 86400000 > 120) throw new Error('Split by day: choose at most about 4 months');
  return a;
}

// Stock ageing: optional from / to (the day the stock came in; no 2-year limit, missing = all stock) and ageing days
// minAge .. maxAge (0–36500); same as Ageing in QbizoRepository.cs.
function ageingParams(p) {
  const from = p.from != null ? dateParam(p.from, 'from date') : new Date('1900-01-01T00:00:00Z');
  const to = p.to != null ? dateParam(p.to, 'to date') : new Date('9999-12-31T00:00:00Z');
  if (to < from) throw new Error('"To" date is before "From" date');
  const days = int(p.minAge, 0, 36500, 0), maxdays = int(p.maxAge, 0, 36500, 36500);
  if (maxdays < days) throw new Error('Ageing days "to" is less than "from"');
  return { from, to, days, maxdays };
}

// Item search text: up to 4 words, each as a LIKE pattern (ESCAPE backslash); same as ItemSearch in QbizoRepository.cs.
const likeEscape = s => s.replace(/[\\%_[]/g, ch => "\\" + ch);
function itemSearchParams(p) {
  let q = String(p.q ?? "").trim();
  if (!q) throw new Error("Type a name, code, description or barcode");
  if (q.length > 100) q = q.slice(0, 100);
  const seen = new Set();
  const words = q.split(/\s+/).filter(w => { const k = w.toUpperCase(); if (!w || seen.has(k)) return false; seen.add(k); return true; })
                 .slice(0, 4).map(w => "%" + likeEscape(w) + "%");
  while (words.length < 4) words.push("%");
  return { words, exact: q, prefix: likeEscape(q) + "%", limit: int(p.limit, 5, 200, 50) };
}

// Bill lookup: "id" (Qbizo TransactionID) or "no" (printed bill number); same as Bill in QbizoRepository.cs.
function billParams(p) {
  const id = Math.max(0, parseInt(p.id, 10) || 0);
  const no = String(p.no ?? "").trim().slice(0, 30);
  if (!id && !no) throw new Error("Enter the bill number");
  return { id, exact: id ? "" : no };
}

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

  /** Sales by category, group and brand (brand = ItemBatches.BrandID -> GeneralMaster; "GENERAL" = no brand), per period
   *  when split (day, week starting Monday, month). Same as the server. */
  salesMix: {
    params: mixParams,
    sql: `${RU}
      ;WITH ${S},
      l AS (SELECT CASE @days WHEN 1 THEN CONVERT(CHAR(10), CAST(s.TransactionDate AS DATE), 120)
                              WHEN 2 THEN CONVERT(CHAR(10), DATEADD(DAY, -((DATEPART(WEEKDAY, s.TransactionDate) + @@DATEFIRST - 2) % 7), CAST(s.TransactionDate AS DATE)), 120)
                              WHEN 3 THEN CONVERT(CHAR(7), s.TransactionDate, 120) ELSE '' END AS period,
                   ISNULL(pc.CategoryName, 'Other') AS category, ISNULL(pg.GroupName, 'Other') AS item_group,
                   ISNULL(NULLIF(LTRIM(RTRIM(gm.Name)), ''), 'GENERAL') AS brand,
                   x.TransactionID, x.Quantity, x.NetTotal, x.Profit
            FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
            LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
            LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
            LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
            LEFT JOIN dbo.ItemBatches b ON b.ItemBatchID = x.ItemBatchID
            LEFT JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = b.BrandID)
      SELECT period, category, item_group, brand, SUM(Quantity) AS qty, SUM(NetTotal) AS sales, SUM(Profit) AS profit,
             COUNT(DISTINCT TransactionID) AS bills
      FROM l GROUP BY period, category, item_group, brand ORDER BY period, sales DESC`,
  },

  /** Sales by supplier (same as QbizoRepository.cs "supplierSales"). */
  supplierSales: {
    params: range,
    sql: `${RU}
      -- Sales by supplier: each bill line in [@from, @to] goes to the supplier its batch was bought from (the first purchase
      -- bill of that batch); a batch without a purchase bill goes to the item's latest supplier; none at all = 0 (opening stock).
      -- 1 one row per supplier and item: qty, line sales (NetTotal, after discounts), Qbizo profit, bills, the item's stock now
      --   (without the Damage warehouse) and price-list prices; 2 bills per supplier (a bill with 2 suppliers' items counts for both).
      DECLARE @l TABLE (supplier_id BIGINT, item_id BIGINT, TransactionID BIGINT, qty DECIMAL(18,3), sales DECIMAL(18,2), profit DECIMAL(18,2));
      ;WITH ${S},
      bs AS (SELECT ItemBatchID, LedgerID FROM (SELECT ItemBatchID, LedgerID, ROW_NUMBER() OVER (PARTITION BY ItemBatchID ORDER BY TransactionDate, TransactionID) AS rn
                                                FROM dbo.StockMovement WHERE VoucherType = 2 AND ISNULL(IsDeleted, 0) = 0 AND LedgerID IS NOT NULL) a WHERE rn = 1),
      isup AS (SELECT ItemID, LedgerID FROM (SELECT ItemID, LedgerID, ROW_NUMBER() OVER (PARTITION BY ItemID ORDER BY TransactionDate DESC, TransactionID DESC) AS rn
                                             FROM dbo.StockMovement WHERE VoucherType = 2 AND ISNULL(IsDeleted, 0) = 0 AND LedgerID IS NOT NULL) a WHERE rn = 1)
      INSERT @l (supplier_id, item_id, TransactionID, qty, sales, profit)
      SELECT COALESCE(bs.LedgerID, isup.LedgerID, 0), x.ItemCode, x.TransactionID, x.Quantity, x.NetTotal, x.Profit
      FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
      LEFT JOIN bs ON bs.ItemBatchID = x.ItemBatchID
      LEFT JOIN isup ON isup.ItemID = x.ItemCode;
      ;WITH g AS (SELECT supplier_id, item_id, SUM(qty) AS qty, SUM(sales) AS sales, SUM(profit) AS profit, COUNT(DISTINCT TransactionID) AS bills
                  FROM @l GROUP BY supplier_id, item_id),
      st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
             FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
             WHERE b.IsDeleted = 0 AND b.ItemID IN (SELECT item_id FROM g) GROUP BY b.ItemID)
      SELECT g.supplier_id,
             CASE WHEN g.supplier_id = 0 THEN N'No purchase bill (opening stock)'
                  ELSE ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CONCAT(N'Ledger ', g.supplier_id)) END AS supplier,
             COALESCE(NULLIF(LTRIM(RTRIM(sp.Mobile)), N''), NULLIF(LTRIM(RTRIM(sp.Phone)), N''), NULLIF(LTRIM(RTRIM(sp.ContactPhone)), N''), NULLIF(LTRIM(RTRIM(sp.WorkPhone)), N'')) AS phone,
             g.item_id, im.ItemCode AS code, im.ItemName AS item, ISNULL(pc.CategoryName, N'Other') AS category, ISNULL(pg.GroupName, N'Other') AS item_group,
             ISNULL(br.brand, N'GENERAL') AS brand,
             CAST(g.qty AS DECIMAL(18,3)) AS qty, CAST(g.sales AS DECIMAL(18,2)) AS sales, CAST(g.profit AS DECIMAL(18,2)) AS profit, g.bills,
             CAST(ISNULL(st.stock, 0) AS DECIMAL(18,3)) AS stock, CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price
      FROM g
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = g.item_id
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN st ON st.ItemID = g.item_id
      OUTER APPLY (SELECT TOP 1 p.PersonName, p.Mobile, p.Phone, p.ContactPhone, p.WorkPhone FROM dbo.Persons p WHERE p.LedgerID = g.supplier_id AND g.supplier_id <> 0) sp
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches b JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = b.BrandID
                   WHERE b.ItemID = g.item_id AND b.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL') ORDER BY b.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = g.item_id AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      ORDER BY supplier, g.sales DESC;
      SELECT supplier_id, COUNT(DISTINCT TransactionID) AS bills FROM @l GROUP BY supplier_id;`,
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

  /** Stock ageing per item (FIFO on StockMovement stock-in rows; opening stock aged from item creation). Same as the server.
   *  Only pieces that came in between @from and @to and are @days .. @maxdays old; stock_all = the whole stock in hand. */
  ageing: {
    params: ageingParams,
    sql: `${RU}
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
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
      agf AS (SELECT ItemID, age, d, q FROM ag WHERE d >= @from AND d <= @to AND age >= @days AND age <= @maxdays),
      a AS (SELECT ItemID, SUM(q) AS qty, MAX(age) AS max_age, SUM(CASE WHEN age <= 30 THEN q ELSE 0 END) AS d30, SUM(CASE WHEN age BETWEEN 31 AND 60 THEN q ELSE 0 END) AS d60,
                   SUM(CASE WHEN age BETWEEN 61 AND 90 THEN q ELSE 0 END) AS d90, SUM(CASE WHEN age BETWEEN 91 AND 180 THEN q ELSE 0 END) AS d180,
                   SUM(CASE WHEN age > 180 THEN q ELSE 0 END) AS d181, SUM(q * age) / NULLIF(SUM(q), 0) AS avg_age, MIN(d) AS oldest
            FROM agf GROUP BY ItemID HAVING SUM(q) > 0.0001),
      mv AS (SELECT ItemID, MAX(CASE WHEN VoucherType = 1 THEN TransactionDate END) AS last_sale,
                    MAX(CASE WHEN VoucherType = 2 THEN TransactionDate END) AS last_purchase,
                    SUM(CASE WHEN VoucherType = 1 AND TransactionDate >= DATEADD(DAY, -29, @today) THEN BaseQuantity ELSE 0 END) AS sold30,
                    SUM(CASE WHEN VoucherType = 1 THEN BaseQuantity ELSE 0 END) AS sold_total
             FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 GROUP BY ItemID)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pg.GroupName AS item_group, pc.CategoryName AS category,
             CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price, CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price,
             CAST(a.qty AS DECIMAL(18,3)) AS stock, CAST(a.qty * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS stock_cost,
             CAST(st.stock AS DECIMAL(18,3)) AS stock_all, a.max_age,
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

  /** Latest bills, newest first: in the period (from / to) or, from older callers, the last "days" days (1–7, default 2);
   *  limit 5–200 (default 10). GP % = profit / line sales. 1. bills 2. count, total, profit, GP %, since / until
   *  (same as QbizoRepository.cs "recentBills"). */
  recentBills: {
    params: p => {
      const limit = int(p.limit, 5, 200, 10);
      if (p.from != null || p.to != null) return { ...range(p), days: 0, limit };
      const today = new Date(new Date().toISOString().slice(0, 10) + "T00:00:00Z");
      return { days: int(p.days, 1, 7, 2), limit, from: today, to: today };
    },
    sql: `${RU}
      DECLARE @today DATETIME = CAST(CONVERT(CHAR(8), GETDATE(), 112) AS DATETIME);
      DECLARE @f DATETIME = CASE WHEN @days > 0 THEN DATEADD(DAY, 1 - @days, @today) ELSE @from END;
      DECLARE @t DATETIME = CASE WHEN @days > 0 THEN DATEADD(DAY, 1, @today) ELSE DATEADD(DAY, 1, @to) END;
      ;WITH s AS (SELECT * FROM dbo.SalesHeader WHERE IsActive = 1 AND IsDeleted = 0 AND TransactionDate >= @f AND TransactionDate < @t),
      b AS (SELECT TOP (@limit) s.*, d.qty, d.lines, d.sales, d.profit
            FROM s OUTER APPLY (SELECT SUM(x.Quantity) AS qty, COUNT(*) AS lines, SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit
                                FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) d
            ORDER BY s.TransactionDate DESC, s.TransactionID DESC)
      SELECT b.TransactionID AS id, b.VoucherNumber AS bill_no, CONVERT(CHAR(10), b.TransactionDate, 120) AS date,
             CONVERT(CHAR(5), b.TransactionDate, 108) AS time, b.qty, b.lines,
             b.TotalDiscount AS discount, b.GrandTotal AS total, b.profit,
             CAST(CASE WHEN b.sales > 0 THEN b.profit * 100 / b.sales END AS DECIMAL(9,1)) AS gp_pct,
             STUFF((SELECT DISTINCT ', ' + ISNULL(pm.Name, 'Other') FROM dbo.PaymentDetails pd LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
                    WHERE pd.InvoiceTransactionID = b.TransactionID FOR XML PATH('')), 1, 2, '') AS paid_by,
             NULLIF(LTRIM(RTRIM(ISNULL(b.PartyName, ''))), '') AS customer, NULLIF(LTRIM(RTRIM(ISNULL(b.PartyMobile, ''))), '') AS mobile
      FROM b ORDER BY b.TransactionDate DESC, b.TransactionID DESC;
      SELECT COUNT(*) AS bills, ISNULL(SUM(s.GrandTotal), 0) AS total, ISNULL(SUM(d.profit), 0) AS profit,
             CAST(CASE WHEN SUM(d.sales) > 0 THEN SUM(d.profit) * 100 / SUM(d.sales) END AS DECIMAL(9,1)) AS gp_pct,
             CONVERT(CHAR(10), @f, 120) AS since, CONVERT(CHAR(10), DATEADD(DAY, -1, @t), 120) AS until
      FROM dbo.SalesHeader s
      OUTER APPLY (SELECT SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) d
      WHERE s.IsActive = 1 AND s.IsDeleted = 0 AND s.TransactionDate >= @f AND s.TransactionDate < @t;`,
  },

  /** Lines of one bill. */
  billItems: {
    params: p => ({ id: int(p.id, 1, 2147483647, 0) }),
    sql: `${RU}
      SELECT x.SlNo AS sl, x.ItemCode AS item_id, ISNULL(im.ItemName, x.ItemDescription) AS item, im.ItemCode AS code, x.Quantity AS qty, x.UnitPrice AS price,
             x.Discount AS discount, x.NetTotal AS total, x.Profit AS profit, pg.GroupName AS item_group
      FROM dbo.SalesDetails x
      JOIN dbo.SalesHeader h ON h.TransactionID = x.TransactionID AND h.IsActive = 1 AND h.IsDeleted = 0
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      WHERE x.TransactionID = @id ORDER BY x.SlNo, x.TransactionDetailID`,
  },

  /** One bill with its lines, by Qbizo id or printed bill number (same as QbizoRepository.cs "bill"). 1. header 2. lines */
  bill: {
    params: billParams,
    sql: `${RU}
      DECLARE @tid BIGINT;
      SELECT TOP 1 @tid = h.TransactionID FROM dbo.SalesHeader h
      WHERE h.IsActive = 1 AND h.IsDeleted = 0
        AND ((@id > 0 AND h.TransactionID = @id) OR (@id = 0 AND CAST(h.VoucherNumber AS NVARCHAR(30)) = @exact))
      ORDER BY h.TransactionDate DESC;
      SELECT s.TransactionID AS id, s.VoucherNumber AS bill_no, CONVERT(CHAR(10), s.TransactionDate, 120) AS date,
             CONVERT(CHAR(5), s.TransactionDate, 108) AS time,
             (SELECT SUM(x.Quantity) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS qty,
             (SELECT COUNT(*) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS lines,
             s.TotalDiscount AS discount, s.TotalTax AS tax, s.GrandTotal AS total,
             t.line_sales, t.line_sales - s.GrandTotal AS bill_discount, t.cost, t.profit AS gp_before,
             s.GrandTotal - t.cost AS gp, CASE WHEN s.GrandTotal <> 0 THEN (s.GrandTotal - t.cost) * 100.0 / s.GrandTotal END AS gp_pct,
             STUFF((SELECT DISTINCT ', ' + ISNULL(pm.Name, 'Other') FROM dbo.PaymentDetails pd LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
                    WHERE pd.InvoiceTransactionID = s.TransactionID FOR XML PATH('')), 1, 2, '') AS paid_by,
             NULLIF(LTRIM(RTRIM(ISNULL(s.PartyName, ''))), '') AS customer, NULLIF(LTRIM(RTRIM(ISNULL(s.PartyMobile, ''))), '') AS mobile
      FROM dbo.SalesHeader s
      CROSS APPLY (SELECT SUM(x.NetTotal) AS line_sales, SUM(x.NetTotal - x.Profit) AS cost, SUM(x.Profit) AS profit
                   FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) t
      WHERE s.TransactionID = @tid;
      SELECT x.SlNo AS sl, x.ItemCode AS item_id, ISNULL(im.ItemName, x.ItemDescription) AS item, im.ItemCode AS code, x.Quantity AS qty, x.UnitPrice AS price,
             x.Discount AS discount, x.NetTotal AS total,
             x.NetTotal - x.Profit AS cost, CASE WHEN x.Quantity <> 0 THEN (x.NetTotal - x.Profit) / x.Quantity END AS unit_cost,
             x.Profit AS gp, CASE WHEN x.NetTotal <> 0 THEN x.Profit * 100.0 / x.NetTotal END AS gp_pct,
             CASE WHEN t.line_sales <> 0 THEN (t.line_sales - h.GrandTotal) * x.NetTotal / t.line_sales ELSE 0 END AS bill_disc_share,
             x.Profit - CASE WHEN t.line_sales <> 0 THEN (t.line_sales - h.GrandTotal) * x.NetTotal / t.line_sales ELSE 0 END AS gp_after
      FROM dbo.SalesDetails x
      JOIN dbo.SalesHeader h ON h.TransactionID = x.TransactionID
      CROSS APPLY (SELECT SUM(y.NetTotal) AS line_sales FROM dbo.SalesDetails y WHERE y.TransactionID = x.TransactionID) t
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
      WHERE x.TransactionID = @tid ORDER BY x.SlNo, x.TransactionDetailID`,
  },

  /** Item lookup (same rules as QbizoRepository.cs "itemSearch"): every word of q in code, name, descriptions, alias, part no, HSN, group, category or a barcode. */
  itemSearch: {
    params: itemSearchParams,
    sql: `${RU}
      ;WITH bc AS (SELECT ItemID, LTRIM(RTRIM(Barcode)) AS code FROM dbo.ItemBarcodes WHERE IsDeleted = 0 AND ISNULL(Barcode, '') <> ''
                   UNION SELECT ItemID, LTRIM(RTRIM(EANBarcode)) FROM dbo.ItemBatches WHERE IsDeleted = 0 AND ISNULL(EANBarcode, '') <> ''
                   UNION SELECT ItemID, CAST(SystemBarcode AS NVARCHAR(30)) FROM dbo.ItemBatches WHERE IsDeleted = 0 AND SystemBarcode IS NOT NULL),
      hit AS (
          SELECT TOP (@limit) im.ItemID,
                 CASE WHEN im.ItemCode = @exact OR EXISTS (SELECT 1 FROM bc WHERE bc.ItemID = im.ItemID AND bc.code = @exact) THEN 0
                      WHEN im.ItemName LIKE @prefix ESCAPE '\\' OR im.ItemCode LIKE @prefix ESCAPE '\\' THEN 1 ELSE 2 END AS rnk
          FROM dbo.ItemMaster im
          LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
          LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
          CROSS APPLY (SELECT CONCAT(im.ItemCode, N' ', im.ItemName, N' ', im.Description, N' ', im.Description1, N' ', im.Description2, N' ',
                                     im.Alias, N' ', im.PartNo, N' ', im.ManufacturerItemCode, N' ', im.HSNCode, N' ', pg.GroupName, N' ', pc.CategoryName,
                                     (SELECT N' ' + bc.code FROM bc WHERE bc.ItemID = im.ItemID FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)')) AS hay) h
          WHERE im.IsDeleted = 0
            AND h.hay LIKE @w1 ESCAPE '\\' AND h.hay LIKE @w2 ESCAPE '\\' AND h.hay LIKE @w3 ESCAPE '\\' AND h.hay LIKE @w4 ESCAPE '\\'
          ORDER BY rnk, im.ItemName)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item,
             NULLIF(LTRIM(RTRIM(CONCAT(im.Description, N' ', im.Description1, N' ', im.Description2))), N'') AS description,
             pc.CategoryName AS category, pg.GroupName AS item_group, u.UnitCode AS unit,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(NULLIF(pr.MRP, 0) AS DECIMAL(18,2)) AS mrp,
             CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price,
             CAST(ISNULL(st.stock, 0) AS DECIMAL(18,3)) AS stock, CAST(ISNULL(st.damage, 0) AS DECIMAL(18,3)) AS damage,
             CAST(NULLIF(im.ReOrderLevel, 0) AS DECIMAL(18,3)) AS reorder_level,
             CONVERT(CHAR(10), ls.last_sale, 120) AS last_sale, hit.rnk AS match_rank
      FROM hit
      JOIN dbo.ItemMaster im ON im.ItemID = hit.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      OUTER APPLY (SELECT SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock, SUM(CASE WHEN w.Name = N'Damage' THEN ws.Stock ELSE 0 END) AS damage
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0) st
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice, p.MRP FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      OUTER APPLY (SELECT MAX(m.TransactionDate) AS last_sale FROM dbo.StockMovement m WHERE m.ItemID = im.ItemID AND m.VoucherType = 1 AND ISNULL(m.IsDeleted, 0) = 0) ls
      ORDER BY hit.rnk, im.ItemName`,
  },

  /** One item in full: item, stock per warehouse, batches, prices per unit, barcodes, sales per month, latest movements. */
  // Price and stock of every active item, for the online shop's 30-minute sync (same as QbizoRepository.cs "shopStock").
  shopStock: {
    params: () => ({}),
    sql: `${RU}
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID)
      SELECT im.ItemID AS item_id, CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(NULLIF(pr.MRP, 0) AS DECIMAL(18,2)) AS mrp,
             CAST(CASE WHEN st.stock > 0 THEN st.stock ELSE 0 END AS DECIMAL(18,3)) AS stock
      FROM dbo.ItemMaster im
      LEFT JOIN st ON st.ItemID = im.ItemID
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.MRP FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE im.IsDeleted = 0`,
  },
  // Items in stock for the online shop import (same as QbizoRepository.cs "webCatalog").
  /** Product Photos: every active item (same as QbizoRepository.cs "photoItems"). */
  photoItems: {
    params: () => ({}),
    sql: `${RU}
      -- Every active item for Product Photos (photos are kept in the ERP): code, name, category, group, brand, barcode,
      -- selling price (base unit, latest batch) and stock now without the Damage warehouse (0 when none).
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, ISNULL(pc.CategoryName, N'Other') AS category, ISNULL(pg.GroupName, N'Other') AS item_group,
             ISNULL(br.brand, N'GENERAL') AS brand, COALESCE(bc.ean, bc2.ean) AS barcode,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(CASE WHEN st.stock > 0 THEN st.stock ELSE 0 END AS DECIMAL(18,3)) AS stock
      FROM dbo.ItemMaster im
      LEFT JOIN st ON st.ItemID = im.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches b JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = b.BrandID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL')
                   ORDER BY b.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(b.EANBarcode)) AS ean FROM dbo.ItemBatches b
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND LEN(LTRIM(RTRIM(ISNULL(b.EANBarcode, N'')))) BETWEEN 4 AND 20
                   ORDER BY b.ItemBatchID DESC) bc
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(x.Barcode)) AS ean FROM dbo.ItemBarcodes x
                   WHERE x.ItemID = im.ItemID AND x.IsDeleted = 0 AND LEN(LTRIM(RTRIM(ISNULL(x.Barcode, N'')))) BETWEEN 4 AND 20) bc2
      OUTER APPLY (SELECT TOP 1 p.SalesPrice FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE im.IsActive = 1 AND im.IsDeleted = 0
      ORDER BY ISNULL(pc.CategoryName, N'Other'), im.ItemName;`,
  },

  webCatalog: {
    params: () => ({}),
    sql: `${RU}
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pc.CategoryName AS category, pg.GroupName AS item_group,
             br.brand, COALESCE(bc.ean, bc2.ean) AS ean,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(NULLIF(pr.MRP, 0) AS DECIMAL(18,2)) AS mrp,
             CAST(st.stock AS DECIMAL(18,3)) AS stock, CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price,
             NULLIF(LTRIM(RTRIM(im.HSNCode)), N'') AS hsn
      FROM dbo.ItemMaster im
      JOIN st ON st.ItemID = im.ItemID AND st.stock > 0
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches b JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = b.BrandID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL')
                   ORDER BY b.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(b.EANBarcode)) AS ean FROM dbo.ItemBatches b
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND LEN(LTRIM(RTRIM(ISNULL(b.EANBarcode, N'')))) BETWEEN 8 AND 14
                     AND LTRIM(RTRIM(b.EANBarcode)) NOT LIKE N'%[^0-9]%' ORDER BY b.ItemBatchID DESC) bc
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(x.Barcode)) AS ean FROM dbo.ItemBarcodes x
                   WHERE x.ItemID = im.ItemID AND x.IsDeleted = 0 AND LEN(LTRIM(RTRIM(ISNULL(x.Barcode, N'')))) BETWEEN 8 AND 14
                     AND LTRIM(RTRIM(x.Barcode)) NOT LIKE N'%[^0-9]%') bc2
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.MRP, p.PurchasePrice FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE im.IsActive = 1 AND im.IsDeleted = 0
      ORDER BY CASE WHEN br.brand IS NULL THEN 1 ELSE 0 END, pc.CategoryName, im.ItemName`,
  },

  // Cash & bank books of the till (same as QbizoRepository.cs "cashBank").
  cashBank: {
    params: () => ({}),
    sql: `${RU}
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      -- 1. cash and bank books (Accounts in groups Cash In Hand / Bank and their sub-groups): balance now, today and yesterday in / out
      ;WITH grp AS (SELECT GroupID, GroupName, CASE WHEN GroupName LIKE N'%Cash%' THEN N'Cash' ELSE N'Bank' END AS kind FROM dbo.AccountGroups
                    WHERE ISNULL(IsDeleted, 0) = 0 AND (GroupName IN (N'Cash In Hand', N'Bank') OR ParentID IN (SELECT GroupID FROM dbo.AccountGroups WHERE GroupName IN (N'Cash In Hand', N'Bank')))),
      acc AS (SELECT a.AccountID, a.Name, g.kind, ISNULL(a.OpeningBalance, 0) AS opening FROM dbo.Accounts a JOIN grp g ON g.GroupID = a.GroupID
              WHERE ISNULL(a.IsDeleted, 0) = 0 AND a.IsActive = 1),
      mv AS (SELECT j.LedgerID, CAST(h.JournalDate AS DATE) AS d, ISNULL(j.DebitAmount, 0) AS dr, ISNULL(j.CreditAmount, 0) AS cr
             FROM dbo.JournalDetails j JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID
             WHERE h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND j.LedgerID IN (SELECT AccountID FROM acc))
      SELECT acc.AccountID AS account_id, acc.Name AS account, acc.kind,
             CAST(acc.opening + ISNULL(SUM(mv.dr - mv.cr), 0) AS DECIMAL(18,2)) AS balance,
             CAST(ISNULL(SUM(CASE WHEN mv.d = @today THEN mv.dr END), 0) AS DECIMAL(18,2)) AS today_in,
             CAST(ISNULL(SUM(CASE WHEN mv.d = @today THEN mv.cr END), 0) AS DECIMAL(18,2)) AS today_out,
             CAST(acc.opening + ISNULL(SUM(CASE WHEN mv.d < @today THEN mv.dr - mv.cr END), 0) AS DECIMAL(18,2)) AS opening_today,
             CAST(ISNULL(SUM(CASE WHEN mv.d >= DATEFROMPARTS(YEAR(@today), MONTH(@today), 1) THEN mv.dr END), 0) AS DECIMAL(18,2)) AS month_in,
             CAST(ISNULL(SUM(CASE WHEN mv.d >= DATEFROMPARTS(YEAR(@today), MONTH(@today), 1) THEN mv.cr END), 0) AS DECIMAL(18,2)) AS month_out,
             CONVERT(CHAR(10), MAX(mv.d), 120) AS last_entry
      FROM acc LEFT JOIN mv ON mv.LedgerID = acc.AccountID
      GROUP BY acc.AccountID, acc.Name, acc.kind, acc.opening
      ORDER BY CASE acc.kind WHEN N'Cash' THEN 0 ELSE 1 END, acc.Name;
      -- 2. cash / bank day by day, last 14 days (sales and everything else)
      ;WITH acc AS (SELECT a.AccountID, CASE WHEN g.GroupName LIKE N'%Cash%' OR pg.GroupName LIKE N'%Cash%' THEN N'Cash' ELSE N'Bank' END AS kind
                    FROM dbo.Accounts a JOIN dbo.AccountGroups g ON g.GroupID = a.GroupID LEFT JOIN dbo.AccountGroups pg ON pg.GroupID = g.ParentID
                    WHERE ISNULL(a.IsDeleted, 0) = 0 AND a.IsActive = 1 AND (g.GroupName IN (N'Cash In Hand', N'Bank') OR pg.GroupName IN (N'Cash In Hand', N'Bank')))
      SELECT CONVERT(CHAR(10), CAST(h.JournalDate AS DATE), 120) AS date,
             CAST(SUM(CASE WHEN acc.kind = N'Cash' THEN ISNULL(j.DebitAmount, 0) ELSE 0 END) AS DECIMAL(18,2)) AS cash_in,
             CAST(SUM(CASE WHEN acc.kind = N'Cash' THEN ISNULL(j.CreditAmount, 0) ELSE 0 END) AS DECIMAL(18,2)) AS cash_out,
             CAST(SUM(CASE WHEN acc.kind = N'Bank' THEN ISNULL(j.DebitAmount, 0) ELSE 0 END) AS DECIMAL(18,2)) AS bank_in,
             CAST(SUM(CASE WHEN acc.kind = N'Bank' THEN ISNULL(j.CreditAmount, 0) ELSE 0 END) AS DECIMAL(18,2)) AS bank_out
      FROM dbo.JournalDetails j JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID JOIN acc ON acc.AccountID = j.LedgerID
      WHERE h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND h.JournalDate >= DATEADD(DAY, -13, @today)
      GROUP BY CAST(h.JournalDate AS DATE) ORDER BY date DESC;
      -- 3. latest 25 cash / bank entries other than sales bills (expenses, returns, transfers), with the other ledger
      ;WITH acc AS (SELECT a.AccountID, a.Name, CASE WHEN g.GroupName LIKE N'%Cash%' OR pg.GroupName LIKE N'%Cash%' THEN N'Cash' ELSE N'Bank' END AS kind
                    FROM dbo.Accounts a JOIN dbo.AccountGroups g ON g.GroupID = a.GroupID LEFT JOIN dbo.AccountGroups pg ON pg.GroupID = g.ParentID
                    WHERE ISNULL(a.IsDeleted, 0) = 0 AND a.IsActive = 1 AND (g.GroupName IN (N'Cash In Hand', N'Bank') OR pg.GroupName IN (N'Cash In Hand', N'Bank')))
      SELECT TOP 25 CONVERT(VARCHAR(16), h.JournalDate, 120) AS date, acc.kind, acc.Name AS account,
             ISNULL(h.VoucherName, N'') AS type, h.VoucherNumber AS no,
             COALESCE(NULLIF(LTRIM(RTRIM(ra.Name)), N''), NULLIF(LTRIM(RTRIM(rp.PersonName)), N''), N'') AS other,
             NULLIF(LTRIM(RTRIM(CONCAT(h.Narration, N' ', j.Description))), N'') AS note,
             CAST(ISNULL(j.DebitAmount, 0) - ISNULL(j.CreditAmount, 0) AS DECIMAL(18,2)) AS amount
      FROM dbo.JournalDetails j JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID JOIN acc ON acc.AccountID = j.LedgerID
      LEFT JOIN dbo.Accounts ra ON ra.AccountID = j.RelatedLedgerID
      LEFT JOIN dbo.Persons rp ON rp.LedgerID = j.RelatedLedgerID
      WHERE h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND ISNULL(h.VoucherName, N'') <> N'SalesInvoice'
        AND (ISNULL(j.DebitAmount, 0) <> 0 OR ISNULL(j.CreditAmount, 0) <> 0)
      ORDER BY h.JournalDate DESC, h.JournalID DESC;
`,
  },
  // Purchase dashboard (same as QbizoRepository.cs "purchaseDash"): totals, per day, suppliers, groups, brands, bills.
  purchaseDash: {
    params: range,
    sql: `${RU}
      -- Purchase dashboard for [@from, @to] from StockMovement (VoucherType 2 = purchase, 4 = purchase return; LedgerID = supplier).
      -- Value = base quantity × cost per base unit (BaseUnitCost, else BaseUnitPrice). Sets: 1 totals, 2 per day, 3 suppliers,
      -- 4 item groups, 5 brands, 6 bills (newest first, 300 at most).
      DECLARE @m TABLE (tid BIGINT, vt INT, vno NVARCHAR(50), ledger BIGINT, item BIGINT, batch BIGINT, d DATE, dt DATETIME, qty DECIMAL(18,3), amt DECIMAL(18,2));
      INSERT INTO @m
      SELECT m.TransactionID, m.VoucherType, CAST(m.VoucherNumber AS NVARCHAR(50)), m.LedgerID, m.ItemID, m.ItemBatchID, CAST(m.TransactionDate AS DATE), m.TransactionDate,
             ABS(m.BaseQuantity), ABS(m.BaseQuantity) * ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice)
      FROM dbo.StockMovement m
      WHERE m.VoucherType IN (2, 4) AND ISNULL(m.IsDeleted, 0) = 0 AND m.TransactionDate >= @from AND m.TransactionDate < DATEADD(DAY, 1, @to);
      SELECT COUNT(DISTINCT CASE WHEN vt = 2 THEN tid END) AS bills, COUNT(DISTINCT CASE WHEN vt = 2 THEN ledger END) AS suppliers,
             COUNT(DISTINCT CASE WHEN vt = 2 THEN item END) AS items, ISNULL(SUM(CASE WHEN vt = 2 THEN qty END), 0) AS qty,
             ISNULL(SUM(CASE WHEN vt = 2 THEN amt END), 0) AS purchases, COUNT(DISTINCT CASE WHEN vt = 4 THEN tid END) AS return_bills,
             ISNULL(SUM(CASE WHEN vt = 4 THEN amt END), 0) AS returns, ISNULL(SUM(CASE WHEN vt = 2 THEN amt ELSE -amt END), 0) AS net,
             COUNT(DISTINCT CASE WHEN vt = 2 THEN d END) AS days_with_purchases,
             (SELECT CONVERT(VARCHAR(16), MAX(TransactionDate), 120) FROM dbo.StockMovement WHERE VoucherType = 2 AND ISNULL(IsDeleted, 0) = 0) AS last_purchase
      FROM @m;
      SELECT CONVERT(CHAR(10), d, 120) AS day, DATENAME(WEEKDAY, d) AS weekday, COUNT(DISTINCT CASE WHEN vt = 2 THEN tid END) AS bills,
             ISNULL(SUM(CASE WHEN vt = 2 THEN qty END), 0) AS qty, ISNULL(SUM(CASE WHEN vt = 2 THEN amt END), 0) AS purchases,
             COUNT(DISTINCT CASE WHEN vt = 4 THEN tid END) AS return_bills, ISNULL(SUM(CASE WHEN vt = 4 THEN amt END), 0) AS returns,
             SUM(CASE WHEN vt = 2 THEN amt ELSE -amt END) AS net
      FROM @m GROUP BY d ORDER BY d;
      SELECT x.ledger AS supplier_id, ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CONCAT(N'Ledger ', x.ledger)) AS supplier,
             COALESCE(NULLIF(LTRIM(RTRIM(sp.Mobile)), N''), NULLIF(LTRIM(RTRIM(sp.Phone)), N'')) AS phone,
             x.bills, x.items, x.qty, x.purchases, x.return_bills, x.returns, x.net, CONVERT(CHAR(10), x.last_date, 120) AS last_date
      FROM (SELECT ledger, COUNT(DISTINCT CASE WHEN vt = 2 THEN tid END) AS bills, COUNT(DISTINCT CASE WHEN vt = 2 THEN item END) AS items,
                   ISNULL(SUM(CASE WHEN vt = 2 THEN qty END), 0) AS qty, ISNULL(SUM(CASE WHEN vt = 2 THEN amt END), 0) AS purchases,
                   COUNT(DISTINCT CASE WHEN vt = 4 THEN tid END) AS return_bills, ISNULL(SUM(CASE WHEN vt = 4 THEN amt END), 0) AS returns,
                   SUM(CASE WHEN vt = 2 THEN amt ELSE -amt END) AS net, MAX(CASE WHEN vt = 2 THEN d END) AS last_date
            FROM @m GROUP BY ledger) x
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = x.ledger
      ORDER BY x.net DESC;
      SELECT ISNULL(pc.CategoryName, N'') AS category, ISNULL(NULLIF(LTRIM(RTRIM(pg.GroupName)), N''), N'No group') AS item_group,
             COUNT(DISTINCT CASE WHEN m.vt = 2 THEN m.item END) AS items, ISNULL(SUM(CASE WHEN m.vt = 2 THEN m.qty END), 0) AS qty,
             ISNULL(SUM(CASE WHEN m.vt = 2 THEN m.amt END), 0) AS purchases, ISNULL(SUM(CASE WHEN m.vt = 4 THEN m.amt END), 0) AS returns,
             SUM(CASE WHEN m.vt = 2 THEN m.amt ELSE -m.amt END) AS net, COUNT(DISTINCT CASE WHEN m.vt = 2 THEN m.ledger END) AS suppliers
      FROM @m m
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = m.item
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      GROUP BY ISNULL(pc.CategoryName, N''), ISNULL(NULLIF(LTRIM(RTRIM(pg.GroupName)), N''), N'No group')
      ORDER BY net DESC;
      SELECT ISNULL(NULLIF(LTRIM(RTRIM(gm.Name)), N''), N'GENERAL') AS brand,
             COUNT(DISTINCT CASE WHEN m.vt = 2 THEN m.item END) AS items, ISNULL(SUM(CASE WHEN m.vt = 2 THEN m.qty END), 0) AS qty,
             ISNULL(SUM(CASE WHEN m.vt = 2 THEN m.amt END), 0) AS purchases, ISNULL(SUM(CASE WHEN m.vt = 4 THEN m.amt END), 0) AS returns,
             SUM(CASE WHEN m.vt = 2 THEN m.amt ELSE -m.amt END) AS net, COUNT(DISTINCT CASE WHEN m.vt = 2 THEN m.ledger END) AS suppliers
      FROM @m m
      LEFT JOIN dbo.ItemBatches b ON b.ItemBatchID = m.batch
      LEFT JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = b.BrandID
      GROUP BY ISNULL(NULLIF(LTRIM(RTRIM(gm.Name)), N''), N'GENERAL')
      ORDER BY net DESC;
      SELECT TOP 300 x.tid AS id, x.vt AS vtype, CASE x.vt WHEN 4 THEN 'Return' ELSE 'Purchase' END AS type, x.vno AS bill_no,
             CONVERT(CHAR(10), x.dt, 120) AS date, CONVERT(CHAR(5), x.dt, 108) AS time, x.ledger AS supplier_id,
             ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CONCAT(N'Ledger ', x.ledger)) AS supplier, x.lines, x.qty, x.amount
      FROM (SELECT tid, vt, MAX(vno) AS vno, MAX(dt) AS dt, MAX(ledger) AS ledger, COUNT(*) AS lines, SUM(qty) AS qty, SUM(amt) AS amount
            FROM @m GROUP BY tid, vt) x
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = x.ledger
      ORDER BY x.dt DESC, x.tid DESC;`,
  },
  // One purchase bill (type 2) or purchase return (type 4) with its lines (same as "purchaseBill").
  purchaseBill: {
    params: p => ({ id: int(p.id, 1, 2147483647, 0), days: parseInt(p.type, 10) === 4 ? 4 : 2 }),
    sql: `${RU}
      -- One purchase (@days = 2) or purchase return (@days = 4) by Qbizo TransactionID @id: 1. header  2. lines
      SELECT TOP 1 m.TransactionID AS id, @days AS vtype, CASE @days WHEN 4 THEN 'Return' ELSE 'Purchase' END AS type,
             CAST(m.VoucherNumber AS NVARCHAR(50)) AS bill_no, CONVERT(CHAR(10), m.TransactionDate, 120) AS date, CONVERT(CHAR(5), m.TransactionDate, 108) AS time,
             m.LedgerID AS supplier_id, ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CONCAT(N'Ledger ', m.LedgerID)) AS supplier,
             COALESCE(NULLIF(LTRIM(RTRIM(sp.Mobile)), N''), NULLIF(LTRIM(RTRIM(sp.Phone)), N'')) AS phone,
             t.lines, t.qty, t.amount
      FROM dbo.StockMovement m
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = m.LedgerID
      CROSS APPLY (SELECT COUNT(*) AS lines, SUM(ABS(BaseQuantity)) AS qty, SUM(ABS(BaseQuantity) * ISNULL(NULLIF(BaseUnitCost, 0), BaseUnitPrice)) AS amount
                   FROM dbo.StockMovement WHERE TransactionID = @id AND VoucherType = @days AND ISNULL(IsDeleted, 0) = 0) t
      WHERE m.TransactionID = @id AND m.VoucherType = @days AND ISNULL(m.IsDeleted, 0) = 0;
      SELECT m.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pg.GroupName AS item_group,
             ISNULL(NULLIF(LTRIM(RTRIM(gm.Name)), N''), N'GENERAL') AS brand, u.UnitCode AS unit,
             CAST(ABS(m.BaseQuantity) AS DECIMAL(18,3)) AS qty, CAST(ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice) AS DECIMAL(18,2)) AS rate,
             CAST(ABS(m.BaseQuantity) * ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice) AS DECIMAL(18,2)) AS amount
      FROM dbo.StockMovement m
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = m.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ItemBatches b ON b.ItemBatchID = m.ItemBatchID
      LEFT JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = b.BrandID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      WHERE m.TransactionID = @id AND m.VoucherType = @days AND ISNULL(m.IsDeleted, 0) = 0
      ORDER BY im.ItemName;`,
  },
  // Over-purchased items (same as QbizoRepository.cs "overPurchase").
  overPurchase: {
    params: p => ({ ...range(p), days: int(p.days, 7, 180, 30), cover: int(p.cover, 7, 365, 60) }),
    sql: `${RU}
      -- Over-purchased items: bought in [@from, @to] (purchases less purchase returns) and still holding more stock than
      -- @cover days of sales at the average daily sales of the last @days (days before the first sale are not counted).
      -- Excess = stock − sales per day × @cover (all of the stock when the item has no sales in the period). Cost per unit =
      -- the average cost on the purchase bills of the period.
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      DECLARE @start DATE = DATEADD(DAY, 1 - @days, @today);
      DECLARE @firstSale DATE = (SELECT CAST(MIN(TransactionDate) AS DATE) FROM dbo.StockMovement WHERE VoucherType = 1 AND ISNULL(IsDeleted, 0) = 0);
      DECLARE @effStart DATE = CASE WHEN @firstSale > @start THEN @firstSale ELSE @start END;
      DECLARE @effDays INT = CASE WHEN DATEDIFF(DAY, @effStart, @today) + 1 < 1 THEN 1 ELSE DATEDIFF(DAY, @effStart, @today) + 1 END;
      ;WITH pb AS (SELECT ItemID,
                          SUM(CASE WHEN VoucherType = 2 THEN ABS(BaseQuantity) ELSE -ABS(BaseQuantity) END) AS bought,
                          SUM(CASE WHEN VoucherType = 2 THEN 1 ELSE -1 END * ABS(BaseQuantity) * ISNULL(NULLIF(BaseUnitCost, 0), BaseUnitPrice)) AS bought_value,
                          SUM(CASE WHEN VoucherType = 2 THEN ABS(BaseQuantity) * ISNULL(NULLIF(BaseUnitCost, 0), BaseUnitPrice) ELSE 0 END)
                            / NULLIF(SUM(CASE WHEN VoucherType = 2 THEN ABS(BaseQuantity) ELSE 0 END), 0) AS unit_cost,
                          COUNT(DISTINCT CASE WHEN VoucherType = 2 THEN TransactionID END) AS bills,
                          MIN(CASE WHEN VoucherType = 2 THEN TransactionDate END) AS first_buy,
                          MAX(CASE WHEN VoucherType = 2 THEN TransactionDate END) AS last_buy
                   FROM dbo.StockMovement
                   WHERE VoucherType IN (2, 4) AND ISNULL(IsDeleted, 0) = 0 AND TransactionDate >= @from AND TransactionDate < DATEADD(DAY, 1, @to)
                   GROUP BY ItemID HAVING SUM(CASE WHEN VoucherType = 2 THEN ABS(BaseQuantity) ELSE 0 END) > 0),
      st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
             FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
             WHERE b.IsDeleted = 0 AND b.ItemID IN (SELECT ItemID FROM pb) GROUP BY b.ItemID),
      sa AS (SELECT m.ItemID,
                    SUM(CASE WHEN m.TransactionDate >= pb.first_buy THEN CASE WHEN m.VoucherType = 1 THEN m.BaseQuantity ELSE -m.BaseQuantity END ELSE 0 END) AS sold_since,
                    SUM(CASE WHEN m.TransactionDate >= @effStart THEN CASE WHEN m.VoucherType = 1 THEN m.BaseQuantity ELSE -m.BaseQuantity END ELSE 0 END) AS sold_pace,
                    MAX(CASE WHEN m.VoucherType = 1 THEN m.TransactionDate END) AS last_sale
             FROM dbo.StockMovement m JOIN pb ON pb.ItemID = m.ItemID
             WHERE m.VoucherType IN (1, 3) AND ISNULL(m.IsDeleted, 0) = 0 AND m.TransactionDate < DATEADD(DAY, 1, @today)
             GROUP BY m.ItemID),
      x AS (SELECT pb.*, ISNULL(st.stock, 0) AS stock, ISNULL(sa.sold_since, 0) AS sold_since,
                   CASE WHEN ISNULL(sa.sold_pace, 0) > 0 THEN sa.sold_pace * 1.0 / @effDays ELSE 0 END AS avg_daily, sa.last_sale
            FROM pb LEFT JOIN st ON st.ItemID = pb.ItemID LEFT JOIN sa ON sa.ItemID = pb.ItemID),
      y AS (SELECT x.*, CASE WHEN x.avg_daily > 0 THEN x.stock / x.avg_daily END AS days_cover,
                   FLOOR(x.stock - x.avg_daily * @cover) AS excess
            FROM x WHERE x.stock > 0)
      SELECT y.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pc.CategoryName AS category, pg.GroupName AS item_group,
             ISNULL(br.brand, N'GENERAL') AS brand, u.UnitCode AS unit,
             ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CASE WHEN lp.LedgerID IS NOT NULL THEN CONCAT(N'Ledger ', lp.LedgerID) END) AS supplier,
             y.bills, CAST(y.bought AS DECIMAL(18,3)) AS bought, CAST(y.bought_value AS DECIMAL(18,2)) AS bought_value, CAST(y.unit_cost AS DECIMAL(18,2)) AS unit_cost,
             CONVERT(CHAR(10), y.first_buy, 120) AS first_buy, CONVERT(CHAR(10), y.last_buy, 120) AS last_buy,
             CAST(y.sold_since AS DECIMAL(18,3)) AS sold_since,
             CAST(CASE WHEN y.bought > 0 THEN y.sold_since * 100.0 / y.bought END AS DECIMAL(9,1)) AS sell_through,
             CAST(y.avg_daily AS DECIMAL(18,3)) AS avg_daily, @effDays AS period_days,
             CAST(y.stock AS DECIMAL(18,3)) AS stock, CAST(y.stock * ISNULL(y.unit_cost, 0) AS DECIMAL(18,2)) AS stock_value,
             CAST(y.days_cover AS DECIMAL(18,0)) AS days_cover,
             CAST(y.excess AS DECIMAL(18,0)) AS excess_qty, CAST(y.excess * ISNULL(y.unit_cost, 0) AS DECIMAL(18,2)) AS excess_value,
             CONVERT(CHAR(10), y.last_sale, 120) AS last_sale,
             CASE WHEN y.sold_since <= 0 THEN N'Not sold' WHEN y.avg_daily <= 0 THEN N'No recent sales'
                  WHEN y.days_cover > @cover * 3 THEN N'Heavily over' ELSE N'Over' END AS status
      FROM y
      JOIN dbo.ItemMaster im ON im.ItemID = y.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches ib2 JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = ib2.BrandID
                   WHERE ib2.ItemID = y.ItemID AND ib2.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL') ORDER BY ib2.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 m.LedgerID FROM dbo.StockMovement m
                   WHERE m.ItemID = y.ItemID AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0 AND m.TransactionDate >= @from AND m.TransactionDate < DATEADD(DAY, 1, @to)
                   ORDER BY m.TransactionDate DESC, m.TransactionID DESC) lp
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = lp.LedgerID
      WHERE y.excess >= 1
      ORDER BY y.excess * ISNULL(y.unit_cost, 0) DESC, y.excess DESC;`,
  },
  // Slow-moving items (same as QbizoRepository.cs "slowMoving").
  slowMoving: {
    params: p => ({ days: int(p.days, 14, 365, 60), cover: int(p.cover, 30, 730, 90), within: int(p.within, 0, 180, 30) }),
    sql: `${RU}
      -- Slow-moving items: items with stock (Damage warehouse left out) that sell slower than @cover days of stock, or not
      -- at all, at the average daily sales of the last @days. An item's pace starts at the latest of: the start of the window,
      -- the shop's first sale, the item's first purchase (or creation). Items that came in less than @within days ago are
      -- left out (too new to judge). Cost per unit = latest purchase cost, else the item's purchase price.
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      DECLARE @start DATE = DATEADD(DAY, 1 - @days, @today);
      DECLARE @firstSale DATE = (SELECT CAST(MIN(TransactionDate) AS DATE) FROM dbo.StockMovement WHERE VoucherType = 1 AND ISNULL(IsDeleted, 0) = 0);
      DECLARE @base DATE = CASE WHEN @firstSale > @start THEN @firstSale ELSE @start END;
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID HAVING SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) > 0),
      mv AS (SELECT m.ItemID,
                    MIN(CASE WHEN m.VoucherType = 2 THEN m.TransactionDate END) AS first_buy,
                    MAX(CASE WHEN m.VoucherType = 2 THEN m.TransactionDate END) AS last_buy,
                    MAX(CASE WHEN m.VoucherType = 1 THEN m.TransactionDate END) AS last_sale,
                    SUM(CASE WHEN m.VoucherType = 1 THEN m.BaseQuantity WHEN m.VoucherType = 3 THEN -m.BaseQuantity ELSE 0 END) AS sold_total
             FROM dbo.StockMovement m JOIN st ON st.ItemID = m.ItemID
             WHERE m.VoucherType IN (1, 2, 3) AND ISNULL(m.IsDeleted, 0) = 0
             GROUP BY m.ItemID),
      x AS (SELECT st.ItemID, st.stock, mv.first_buy, mv.last_buy, mv.last_sale, ISNULL(mv.sold_total, 0) AS sold_total,
                   CAST(ISNULL(mv.first_buy, im.CreatedDate) AS DATE) AS first_in
            FROM st JOIN dbo.ItemMaster im ON im.ItemID = st.ItemID LEFT JOIN mv ON mv.ItemID = st.ItemID),
      p AS (SELECT x.*, CASE WHEN x.first_in > @base THEN x.first_in ELSE @base END AS pace_from FROM x
            WHERE DATEDIFF(DAY, x.first_in, @today) >= @within),
      sa AS (SELECT p.ItemID, SUM(CASE WHEN m.VoucherType = 1 THEN m.BaseQuantity ELSE -m.BaseQuantity END) AS sold
             FROM p JOIN dbo.StockMovement m ON m.ItemID = p.ItemID
             WHERE m.VoucherType IN (1, 3) AND ISNULL(m.IsDeleted, 0) = 0 AND m.TransactionDate >= p.pace_from AND m.TransactionDate < DATEADD(DAY, 1, @today)
             GROUP BY p.ItemID),
      y AS (SELECT p.*, ISNULL(sa.sold, 0) AS sold, DATEDIFF(DAY, p.pace_from, @today) + 1 AS pace_days,
                   CASE WHEN ISNULL(sa.sold, 0) > 0 THEN sa.sold * 1.0 / (DATEDIFF(DAY, p.pace_from, @today) + 1) ELSE 0 END AS avg_daily
            FROM p LEFT JOIN sa ON sa.ItemID = p.ItemID),
      z AS (SELECT y.*, CASE WHEN y.avg_daily > 0 THEN y.stock / y.avg_daily END AS days_cover FROM y)
      SELECT z.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pc.CategoryName AS category, pg.GroupName AS item_group,
             ISNULL(br.brand, N'GENERAL') AS brand, u.UnitCode AS unit,
             ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CASE WHEN lp.LedgerID IS NOT NULL THEN CONCAT(N'Ledger ', lp.LedgerID) END) AS supplier,
             CAST(z.stock AS DECIMAL(18,3)) AS stock, CAST(ISNULL(lp.cost, pr.PurchasePrice) AS DECIMAL(18,2)) AS unit_cost,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price,
             CAST(z.stock * ISNULL(ISNULL(lp.cost, pr.PurchasePrice), 0) AS DECIMAL(18,2)) AS stock_value,
             CAST(z.stock * ISNULL(pr.SalesPrice, 0) AS DECIMAL(18,2)) AS sell_value,
             CAST(z.sold AS DECIMAL(18,3)) AS sold, z.pace_days, CAST(z.avg_daily AS DECIMAL(18,3)) AS avg_daily,
             CAST(z.days_cover AS DECIMAL(18,0)) AS days_cover, CAST(z.sold_total AS DECIMAL(18,3)) AS sold_total,
             CONVERT(CHAR(10), z.first_in, 120) AS first_in, CONVERT(CHAR(10), z.last_buy, 120) AS last_buy, CONVERT(CHAR(10), z.last_sale, 120) AS last_sale,
             DATEDIFF(DAY, ISNULL(CAST(z.last_sale AS DATE), z.first_in), @today) AS idle_days,
             DATEDIFF(DAY, z.first_in, @today) AS age_days,
             CASE WHEN z.sold_total <= 0 THEN N'Never sold' WHEN z.avg_daily <= 0 THEN N'Stopped selling'
                  WHEN z.days_cover > @cover * 2 THEN N'Very slow' ELSE N'Slow' END AS status
      FROM z
      JOIN dbo.ItemMaster im ON im.ItemID = z.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches ib2 JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = ib2.BrandID
                   WHERE ib2.ItemID = z.ItemID AND ib2.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL') ORDER BY ib2.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 m.LedgerID, NULLIF(ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice), 0) AS cost FROM dbo.StockMovement m
                   WHERE m.ItemID = z.ItemID AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0
                   ORDER BY m.TransactionDate DESC, m.TransactionID DESC) lp
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = lp.LedgerID
      OUTER APPLY (SELECT TOP 1 ip.SalesPrice, ip.PurchasePrice FROM dbo.ItemPrices ip JOIN dbo.ItemBatches b ON b.ItemBatchID = ip.ItemBatchID
                   WHERE b.ItemID = z.ItemID AND b.IsDeleted = 0 AND ip.IsDeleted = 0 AND ip.UnitID = im.BaseUnitID
                   ORDER BY ip.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE z.avg_daily <= 0 OR z.days_cover > @cover
      ORDER BY z.stock * ISNULL(ISNULL(lp.cost, pr.PurchasePrice), 0) DESC, z.stock DESC;`,
  },
  // Dead stock (same as QbizoRepository.cs "deadStock").
  deadStock: {
    params: p => ({ days: int(p.days, 15, 730, 60) }),
    sql: `${RU}
      -- Dead stock: items with stock (Damage warehouse left out) and no sale for @days days or more: never sold, or the
      -- last sale (less returns not counted) is @days or more days ago. Items that came in less than @days days ago are left
      -- out (no time to sell yet). Idle days = since the last sale, else since the first purchase (or item creation).
      -- Cost per unit = latest purchase cost, else the item's purchase price.
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID HAVING SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) > 0),
      mv AS (SELECT m.ItemID,
                    MIN(CASE WHEN m.VoucherType = 2 THEN m.TransactionDate END) AS first_buy,
                    MAX(CASE WHEN m.VoucherType = 2 THEN m.TransactionDate END) AS last_buy,
                    MAX(CASE WHEN m.VoucherType = 1 THEN m.TransactionDate END) AS last_sale,
                    SUM(CASE WHEN m.VoucherType = 1 THEN m.BaseQuantity WHEN m.VoucherType = 3 THEN -m.BaseQuantity ELSE 0 END) AS sold_total,
                    COUNT(DISTINCT CASE WHEN m.VoucherType = 2 THEN m.TransactionID END) AS bills
             FROM dbo.StockMovement m JOIN st ON st.ItemID = m.ItemID
             WHERE m.VoucherType IN (1, 2, 3) AND ISNULL(m.IsDeleted, 0) = 0
             GROUP BY m.ItemID),
      x AS (SELECT st.ItemID, st.stock, mv.last_buy, mv.last_sale, ISNULL(mv.sold_total, 0) AS sold_total, ISNULL(mv.bills, 0) AS bills,
                   CAST(ISNULL(mv.first_buy, im.CreatedDate) AS DATE) AS first_in
            FROM st JOIN dbo.ItemMaster im ON im.ItemID = st.ItemID LEFT JOIN mv ON mv.ItemID = st.ItemID),
      z AS (SELECT x.*, DATEDIFF(DAY, ISNULL(CAST(x.last_sale AS DATE), x.first_in), @today) AS idle FROM x
            WHERE DATEDIFF(DAY, x.first_in, @today) >= @days)
      SELECT z.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pc.CategoryName AS category, pg.GroupName AS item_group,
             ISNULL(br.brand, N'GENERAL') AS brand, u.UnitCode AS unit,
             ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CASE WHEN lp.LedgerID IS NOT NULL THEN CONCAT(N'Ledger ', lp.LedgerID) END) AS supplier,
             CAST(z.stock AS DECIMAL(18,3)) AS stock, CAST(ISNULL(lp.cost, pr.PurchasePrice) AS DECIMAL(18,2)) AS unit_cost,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price,
             CAST(z.stock * ISNULL(ISNULL(lp.cost, pr.PurchasePrice), 0) AS DECIMAL(18,2)) AS stock_value,
             CAST(z.stock * ISNULL(pr.SalesPrice, 0) AS DECIMAL(18,2)) AS sell_value,
             CAST(z.sold_total AS DECIMAL(18,3)) AS sold_total, z.bills,
             CONVERT(CHAR(10), z.first_in, 120) AS first_in, CONVERT(CHAR(10), z.last_buy, 120) AS last_buy, CONVERT(CHAR(10), z.last_sale, 120) AS last_sale,
             z.idle AS idle_days, DATEDIFF(DAY, z.first_in, @today) AS age_days,
             CASE WHEN z.idle >= 365 THEN N'Over a year' WHEN z.idle >= 180 THEN N'6–12 months' WHEN z.idle >= 90 THEN N'3–6 months' ELSE N'Under 3 months' END AS band,
             CASE WHEN z.sold_total <= 0 AND z.last_sale IS NULL THEN N'Never sold' ELSE N'No recent sale' END AS status
      FROM z
      JOIN dbo.ItemMaster im ON im.ItemID = z.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches ib2 JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = ib2.BrandID
                   WHERE ib2.ItemID = z.ItemID AND ib2.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL') ORDER BY ib2.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 m.LedgerID, NULLIF(ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice), 0) AS cost FROM dbo.StockMovement m
                   WHERE m.ItemID = z.ItemID AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0
                   ORDER BY m.TransactionDate DESC, m.TransactionID DESC) lp
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = lp.LedgerID
      OUTER APPLY (SELECT TOP 1 ip.SalesPrice, ip.PurchasePrice FROM dbo.ItemPrices ip JOIN dbo.ItemBatches b ON b.ItemBatchID = ip.ItemBatchID
                   WHERE b.ItemID = z.ItemID AND b.IsDeleted = 0 AND ip.IsDeleted = 0 AND ip.UnitID = im.BaseUnitID
                   ORDER BY ip.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE z.idle >= @days
      ORDER BY z.stock * ISNULL(ISNULL(lp.cost, pr.PurchasePrice), 0) DESC, z.idle DESC;`,
  },
  // Negative stock (same as QbizoRepository.cs "negativeStock").
  negativeStock: {
    params: () => ({}),
    sql: `${RU}
      -- Negative stock: items with a stock row below zero in any warehouse / batch (usually sold before the purchase was
      -- entered, or sold from the wrong batch / warehouse). negative_qty = the sum of the rows below zero; stock = the item's
      -- total over all warehouses. Item negative = the total is below zero (a purchase or stock entry is missing); Batch /
      -- warehouse only = the item has enough stock elsewhere (stock sits in another batch / warehouse). Short value =
      -- negative pieces × latest purchase cost, else the item's purchase price.
      ;WITH ws AS (SELECT b.ItemID, ws.WarehouseID, ISNULL(w.Name, CONCAT(N'Warehouse ', ws.WarehouseID)) AS wh, ws.Stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0),
      neg AS (SELECT ItemID, SUM(Stock) AS negative_qty, COUNT(*) AS rows_negative FROM ws WHERE Stock < 0 GROUP BY ItemID),
      tot AS (SELECT ws.ItemID, SUM(ws.Stock) AS stock FROM ws JOIN neg ON neg.ItemID = ws.ItemID GROUP BY ws.ItemID),
      whn AS (SELECT n.ItemID, STUFF((SELECT N', ' + x.wh + N' ' + CAST(CAST(SUM(x.Stock) AS DECIMAL(18,0)) AS NVARCHAR(20))
                                      FROM ws x WHERE x.ItemID = n.ItemID AND x.Stock < 0 GROUP BY x.wh ORDER BY x.wh FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, N'') AS warehouses
              FROM neg n),
      mv AS (SELECT m.ItemID,
                    MAX(CASE WHEN m.VoucherType = 2 THEN m.TransactionDate END) AS last_buy,
                    MAX(CASE WHEN m.VoucherType = 1 THEN m.TransactionDate END) AS last_sale,
                    SUM(CASE WHEN m.VoucherType = 1 THEN m.BaseQuantity WHEN m.VoucherType = 3 THEN -m.BaseQuantity ELSE 0 END) AS sold_total,
                    SUM(CASE WHEN m.VoucherType = 2 THEN m.BaseQuantity WHEN m.VoucherType = 4 THEN -ABS(m.BaseQuantity) ELSE 0 END) AS bought_total
             FROM dbo.StockMovement m JOIN neg ON neg.ItemID = m.ItemID
             WHERE m.VoucherType IN (1, 2, 3, 4) AND ISNULL(m.IsDeleted, 0) = 0
             GROUP BY m.ItemID)
      SELECT n.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item, pc.CategoryName AS category, pg.GroupName AS item_group,
             ISNULL(br.brand, N'GENERAL') AS brand, u.UnitCode AS unit,
             ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CASE WHEN lp.LedgerID IS NOT NULL THEN CONCAT(N'Ledger ', lp.LedgerID) END) AS supplier,
             CAST(n.negative_qty AS DECIMAL(18,3)) AS negative_qty, n.rows_negative, whn.warehouses,
             CAST(t.stock AS DECIMAL(18,3)) AS stock,
             CAST(ISNULL(lp.cost, pr.PurchasePrice) AS DECIMAL(18,2)) AS unit_cost, CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price,
             CAST(-n.negative_qty * ISNULL(ISNULL(lp.cost, pr.PurchasePrice), 0) AS DECIMAL(18,2)) AS short_value,
             CAST(ISNULL(mv.bought_total, 0) AS DECIMAL(18,3)) AS bought_total, CAST(ISNULL(mv.sold_total, 0) AS DECIMAL(18,3)) AS sold_total,
             CONVERT(CHAR(10), mv.last_buy, 120) AS last_buy, CONVERT(CHAR(10), mv.last_sale, 120) AS last_sale,
             CASE WHEN t.stock < 0 THEN CASE WHEN mv.last_buy IS NULL THEN N'Never purchased' ELSE N'Item negative' END
                  ELSE N'Batch / warehouse only' END AS status
      FROM neg n
      JOIN tot t ON t.ItemID = n.ItemID
      JOIN whn ON whn.ItemID = n.ItemID
      JOIN dbo.ItemMaster im ON im.ItemID = n.ItemID
      LEFT JOIN mv ON mv.ItemID = n.ItemID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches ib2 JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = ib2.BrandID
                   WHERE ib2.ItemID = n.ItemID AND ib2.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL') ORDER BY ib2.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 m.LedgerID, NULLIF(ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice), 0) AS cost FROM dbo.StockMovement m
                   WHERE m.ItemID = n.ItemID AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0
                   ORDER BY m.TransactionDate DESC, m.TransactionID DESC) lp
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = lp.LedgerID
      OUTER APPLY (SELECT TOP 1 ip.SalesPrice, ip.PurchasePrice FROM dbo.ItemPrices ip JOIN dbo.ItemBatches b ON b.ItemBatchID = ip.ItemBatchID
                   WHERE b.ItemID = n.ItemID AND b.IsDeleted = 0 AND ip.IsDeleted = 0 AND ip.UnitID = im.BaseUnitID
                   ORDER BY ip.PriceCategoryID, b.ItemBatchID DESC) pr
      ORDER BY CASE WHEN t.stock < 0 THEN 0 ELSE 1 END, -n.negative_qty * ISNULL(ISNULL(lp.cost, pr.PurchasePrice), 0) DESC, n.negative_qty;`,
  },
  // Business ledger (same as QbizoRepository.cs "ledger").
  ledger: {
    params: p => range(p),
    sql: `${RU}
      -- Business ledger since the shop opened (@from, the opening date; everything before it is opening stock) up to @to.
      -- Accounts (Qbizo accounting, JournalDetails of active, not deleted JournalHeader rows), by account group tree:
      -- sales = Income groups (credit − debit), purchases = Purchase group (debit − credit), expenses = Expenses groups other
      -- than Purchase (debit − credit). Balances now (all dates, with opening balances): Cash In Hand, Bank, Accounts Payable
      -- (owed to suppliers), Account Receivable. Stock (StockMovement / WarehouseStocks, Damage warehouse left out):
      -- opening stock = net pieces before @from × average purchase cost before @from (else the item purchase price);
      -- stock now = pieces in stock × latest purchase cost (else the item purchase price); stock_now_mrp = pieces × selling price.
      -- Sets: 1 summary, 2 expenses by account, 3 month by month, 4 income by account.
      DECLARE @end DATETIME = DATEADD(DAY, 1, CAST(@to AS DATE));
      DECLARE @g TABLE (GroupID INT PRIMARY KEY, root NVARCHAR(20));
      ;WITH t AS (SELECT GroupID, CASE WHEN GroupName = N'Income' THEN N'income' WHEN GroupName = N'Expenses' THEN N'expense'
                                       WHEN GroupName = N'Cash In Hand' THEN N'cash' WHEN GroupName = N'Bank' THEN N'bank'
                                       WHEN GroupName = N'Accounts Payable' THEN N'payable' WHEN GroupName = N'Account Receivable' THEN N'receivable'
                                       WHEN GroupName = N'Capital' THEN N'capital' END AS root
                  FROM dbo.AccountGroups WHERE ISNULL(IsDeleted, 0) = 0
                    AND GroupName IN (N'Income', N'Expenses', N'Cash In Hand', N'Bank', N'Accounts Payable', N'Account Receivable', N'Capital')
                  UNION ALL
                  SELECT c.GroupID, CASE WHEN t.root = N'expense' AND c.GroupName = N'Purchase' THEN N'purchase' ELSE t.root END
                  FROM dbo.AccountGroups c JOIN t ON c.ParentID = t.GroupID WHERE ISNULL(c.IsDeleted, 0) = 0)
      INSERT INTO @g SELECT GroupID, MIN(root) FROM t GROUP BY GroupID;
      DECLARE @a TABLE (AccountID BIGINT PRIMARY KEY, name NVARCHAR(200), grp NVARCHAR(200), root NVARCHAR(20), opening DECIMAL(18,2));
      INSERT INTO @a SELECT a.AccountID, LTRIM(RTRIM(a.Name)), g2.GroupName, g.root, ISNULL(a.OpeningBalance, 0)
      FROM dbo.Accounts a JOIN @g g ON g.GroupID = a.GroupID JOIN dbo.AccountGroups g2 ON g2.GroupID = a.GroupID WHERE ISNULL(a.IsDeleted, 0) = 0;
      DECLARE @j TABLE (AccountID BIGINT, d DATE, dr DECIMAL(18,2), cr DECIMAL(18,2));
      INSERT INTO @j SELECT j.LedgerID, CAST(h.JournalDate AS DATE), ISNULL(j.DebitAmount, 0), ISNULL(j.CreditAmount, 0)
      FROM dbo.JournalDetails j JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID JOIN @a a ON a.AccountID = j.LedgerID
      WHERE h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND h.JournalDate < @end;
      -- stock values
      DECLARE @open DECIMAL(18,2), @now DECIMAL(18,2), @openQty DECIMAL(18,3), @nowQty DECIMAL(18,3), @nowMrp DECIMAL(18,2);
      ;WITH q AS (SELECT ItemID,
                         SUM(CASE WHEN VoucherType IN (2, 3) THEN ABS(BaseQuantity) WHEN VoucherType IN (1, 4) THEN -ABS(BaseQuantity) ELSE 0 END) AS qty,
                         SUM(CASE WHEN VoucherType = 2 THEN ABS(BaseQuantity) * ISNULL(NULLIF(BaseUnitCost, 0), BaseUnitPrice) END)
                           / NULLIF(SUM(CASE WHEN VoucherType = 2 THEN ABS(BaseQuantity) END), 0) AS cost
                  FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 AND TransactionDate < @from GROUP BY ItemID)
      SELECT @open = SUM(q.qty * ISNULL(q.cost, pr.PurchasePrice)), @openQty = SUM(q.qty)
      FROM q JOIN dbo.ItemMaster im ON im.ItemID = q.ItemID
      OUTER APPLY (SELECT TOP 1 ip.PurchasePrice FROM dbo.ItemPrices ip JOIN dbo.ItemBatches b ON b.ItemBatchID = ip.ItemBatchID
                   WHERE b.ItemID = q.ItemID AND b.IsDeleted = 0 AND ip.IsDeleted = 0 AND ip.UnitID = im.BaseUnitID ORDER BY ip.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE q.qty > 0;
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID HAVING SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) > 0)
      SELECT @now = SUM(st.stock * ISNULL(lp.cost, pr.PurchasePrice)), @nowQty = SUM(st.stock), @nowMrp = SUM(st.stock * ISNULL(pr.SalesPrice, 0))
      FROM st JOIN dbo.ItemMaster im ON im.ItemID = st.ItemID
      OUTER APPLY (SELECT TOP 1 NULLIF(ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice), 0) AS cost FROM dbo.StockMovement m
                   WHERE m.ItemID = st.ItemID AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0 ORDER BY m.TransactionDate DESC, m.TransactionID DESC) lp
      OUTER APPLY (SELECT TOP 1 ip.PurchasePrice, ip.SalesPrice FROM dbo.ItemPrices ip JOIN dbo.ItemBatches b ON b.ItemBatchID = ip.ItemBatchID
                   WHERE b.ItemID = st.ItemID AND b.IsDeleted = 0 AND ip.IsDeleted = 0 AND ip.UnitID = im.BaseUnitID ORDER BY ip.PriceCategoryID, b.ItemBatchID DESC) pr;
      -- 1. summary
      SELECT CONVERT(CHAR(10), CAST(@from AS DATE), 120) AS opening_date, CONVERT(CHAR(10), CAST(@to AS DATE), 120) AS to_date,
             CAST(ISNULL(@open, 0) AS DECIMAL(18,2)) AS opening_stock, CAST(ISNULL(@openQty, 0) AS DECIMAL(18,0)) AS opening_pieces,
             CAST(SUM(CASE WHEN a.root = N'purchase' AND j.d >= @from THEN j.dr - j.cr ELSE 0 END) AS DECIMAL(18,2)) AS purchases,
             CAST(SUM(CASE WHEN a.root = N'income' AND j.d >= @from THEN j.cr - j.dr ELSE 0 END) AS DECIMAL(18,2)) AS sales,
             CAST(SUM(CASE WHEN a.root = N'expense' AND j.d >= @from THEN j.dr - j.cr ELSE 0 END) AS DECIMAL(18,2)) AS expenses,
             CAST(MAX(c.cash) AS DECIMAL(18,2)) AS cash_now, CAST(MAX(c.bank) AS DECIMAL(18,2)) AS bank_now,
             CAST(MAX(c.payable) AS DECIMAL(18,2)) AS payable_now, CAST(MAX(c.receivable) AS DECIMAL(18,2)) AS receivable_now,
             CAST(SUM(CASE WHEN a.root = N'capital' AND j.d >= @from THEN j.cr - j.dr ELSE 0 END) AS DECIMAL(18,2)) AS capital_in,
             CAST(ISNULL(@now, 0) AS DECIMAL(18,2)) AS stock_now, CAST(ISNULL(@nowQty, 0) AS DECIMAL(18,0)) AS stock_pieces, CAST(ISNULL(@nowMrp, 0) AS DECIMAL(18,2)) AS stock_now_mrp
      FROM @j j JOIN @a a ON a.AccountID = j.AccountID
      CROSS JOIN (SELECT SUM(CASE WHEN root = N'cash' THEN bal END) AS cash, SUM(CASE WHEN root = N'bank' THEN bal END) AS bank,
                         -SUM(CASE WHEN root = N'payable' THEN bal END) AS payable, SUM(CASE WHEN root = N'receivable' THEN bal END) AS receivable
                  FROM (SELECT a.root, a.opening + ISNULL((SELECT SUM(x.dr - x.cr) FROM @j x WHERE x.AccountID = a.AccountID), 0) AS bal FROM @a a) b) c;
      -- 2. expenses by account since @from
      SELECT a.name AS account, a.grp AS account_group, CAST(SUM(j.dr - j.cr) AS DECIMAL(18,2)) AS amount, COUNT(*) AS entries,
             CONVERT(CHAR(10), MAX(j.d), 120) AS last_entry
      FROM @j j JOIN @a a ON a.AccountID = j.AccountID
      WHERE a.root = N'expense' AND j.d >= @from
      GROUP BY a.name, a.grp HAVING SUM(j.dr - j.cr) <> 0 ORDER BY amount DESC;
      -- 3. month by month since @from
      SELECT CONVERT(CHAR(7), j.d, 120) AS month,
             CAST(SUM(CASE WHEN a.root = N'income' THEN j.cr - j.dr ELSE 0 END) AS DECIMAL(18,2)) AS sales,
             CAST(SUM(CASE WHEN a.root = N'purchase' THEN j.dr - j.cr ELSE 0 END) AS DECIMAL(18,2)) AS purchases,
             CAST(SUM(CASE WHEN a.root = N'expense' THEN j.dr - j.cr ELSE 0 END) AS DECIMAL(18,2)) AS expenses
      FROM @j j JOIN @a a ON a.AccountID = j.AccountID
      WHERE j.d >= @from AND a.root IN (N'income', N'purchase', N'expense')
      GROUP BY CONVERT(CHAR(7), j.d, 120) ORDER BY month;
      -- 4. income by account since @from
      SELECT a.name AS account, a.grp AS account_group, CAST(SUM(j.cr - j.dr) AS DECIMAL(18,2)) AS amount
      FROM @j j JOIN @a a ON a.AccountID = j.AccountID
      WHERE a.root = N'income' AND j.d >= @from
      GROUP BY a.name, a.grp HAVING SUM(j.cr - j.dr) <> 0 ORDER BY amount DESC;`,
  },
  // Supplier names (same as supplierNames in QbizoRepository.cs): purchase-money bill supplier pick list.
  supplierNames: {
    params: () => ({}),
    sql: `${RU}
      -- Supplier names: every account under the Accounts Payable group tree (id + name), for the purchase-money bill supplier pick list.
      ;WITH t AS (SELECT GroupID FROM dbo.AccountGroups WHERE ISNULL(IsDeleted, 0) = 0 AND GroupName = N'Accounts Payable'
                  UNION ALL
                  SELECT c.GroupID FROM dbo.AccountGroups c JOIN t ON c.ParentID = t.GroupID WHERE ISNULL(c.IsDeleted, 0) = 0)
      SELECT a.AccountID AS supplier_id, LTRIM(RTRIM(a.Name)) AS supplier
      FROM dbo.Accounts a
      WHERE ISNULL(a.IsDeleted, 0) = 0 AND a.GroupID IN (SELECT GroupID FROM t) AND LTRIM(RTRIM(ISNULL(a.Name, N''))) <> N''
      ORDER BY supplier;`,
  },
  // Supplier payments (same as supplierPayments in QbizoRepository.cs): bills, returns, payments and balance per supplier.
  supplierPayments: {
    params: p => range(p),
    sql: `${RU}
      -- Supplier balance & payments for [@from, @to] from Qbizo accounts: supplier = account under the Accounts Payable group tree.
      -- Owed = credit − debit (with the account opening balance, debit-positive). In the period: billed = credits of purchase
      -- invoices (VoucherType 2), returned = debits of purchase returns (4), paid = every other debit (payments, journals),
      -- other = every other credit (adjustments). balance = opening + billed − returned − paid + other (owed at @to).
      -- Sets: 1 suppliers (with opening or activity), 2 payments in the period (newest first), 3 purchase bills in the period
      -- (to match ERP purchase-money bills whose supplier name differs, by amount and date).
      DECLARE @end DATETIME = DATEADD(DAY, 1, CAST(@to AS DATE));
      DECLARE @g TABLE (GroupID INT PRIMARY KEY);
      ;WITH t AS (SELECT GroupID FROM dbo.AccountGroups WHERE ISNULL(IsDeleted, 0) = 0 AND GroupName = N'Accounts Payable'
                  UNION ALL
                  SELECT c.GroupID FROM dbo.AccountGroups c JOIN t ON c.ParentID = t.GroupID WHERE ISNULL(c.IsDeleted, 0) = 0)
      INSERT INTO @g SELECT DISTINCT GroupID FROM t;
      DECLARE @a TABLE (AccountID BIGINT PRIMARY KEY, name NVARCHAR(200), opening DECIMAL(18,2));
      INSERT INTO @a SELECT a.AccountID, LTRIM(RTRIM(a.Name)), -ISNULL(a.OpeningBalance, 0)
      FROM dbo.Accounts a JOIN @g g ON g.GroupID = a.GroupID WHERE ISNULL(a.IsDeleted, 0) = 0;
      DECLARE @j TABLE (AccountID BIGINT, d DATETIME, vt INT, vname NVARCHAR(100), vno NVARCHAR(60), dr DECIMAL(18,2), cr DECIMAL(18,2), nar NVARCHAR(300));
      INSERT INTO @j SELECT j.LedgerID, h.JournalDate, h.VoucherType, h.VoucherName, CAST(h.VoucherNumber AS NVARCHAR(60)),
             ISNULL(j.DebitAmount, 0), ISNULL(j.CreditAmount, 0), LEFT(LTRIM(RTRIM(ISNULL(NULLIF(j.Description, N''), h.Narration))), 300)
      FROM dbo.JournalDetails j JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID JOIN @a a ON a.AccountID = j.LedgerID
      WHERE h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND h.JournalDate < @end;
      SELECT x.supplier_id, x.supplier, x.opening, x.billed, x.returned, x.paid, x.other,
             CAST(x.opening + x.billed - x.returned - x.paid + x.other AS DECIMAL(18,2)) AS balance, x.bills,
             CONVERT(VARCHAR(10), x.last_bill, 120) AS last_bill, CONVERT(VARCHAR(10), x.last_paid, 120) AS last_paid
      FROM (SELECT a.AccountID AS supplier_id, a.name AS supplier,
                   CAST(a.opening + ISNULL(SUM(CASE WHEN j.d < @from THEN j.cr - j.dr END), 0) AS DECIMAL(18,2)) AS opening,
                   CAST(ISNULL(SUM(CASE WHEN j.d >= @from AND j.vt = 2 THEN j.cr END), 0) AS DECIMAL(18,2)) AS billed,
                   CAST(ISNULL(SUM(CASE WHEN j.d >= @from AND j.vt = 4 THEN j.dr END), 0) AS DECIMAL(18,2)) AS returned,
                   CAST(ISNULL(SUM(CASE WHEN j.d >= @from AND j.vt <> 4 THEN j.dr END), 0) AS DECIMAL(18,2)) AS paid,
                   CAST(ISNULL(SUM(CASE WHEN j.d >= @from AND j.vt NOT IN (2, 4) THEN j.cr END), 0) AS DECIMAL(18,2)) AS other,
                   COUNT(CASE WHEN j.d >= @from AND j.vt = 2 AND j.cr > 0 THEN 1 END) AS bills,
                   MAX(CASE WHEN j.vt = 2 AND j.cr > 0 THEN j.d END) AS last_bill,
                   MAX(CASE WHEN j.vt NOT IN (2, 4) AND j.dr > 0 THEN j.d END) AS last_paid,
                   COUNT(j.AccountID) AS n
            FROM @a a LEFT JOIN @j j ON j.AccountID = a.AccountID
            GROUP BY a.AccountID, a.name, a.opening) x
      WHERE x.opening <> 0 OR x.billed <> 0 OR x.returned <> 0 OR x.paid <> 0 OR x.other <> 0
      ORDER BY balance DESC, x.supplier;
      SELECT TOP 500 CONVERT(VARCHAR(10), j.d, 120) AS date, j.AccountID AS supplier_id, a.name AS supplier, j.vname AS voucher, j.vno AS voucher_no,
             CAST(j.dr AS DECIMAL(18,2)) AS amount, j.nar AS narration
      FROM @j j JOIN @a a ON a.AccountID = j.AccountID
      WHERE j.d >= @from AND j.vt <> 4 AND j.dr > 0
      ORDER BY j.d DESC;
      SELECT CONVERT(VARCHAR(10), j.d, 120) AS date, j.AccountID AS supplier_id, CAST(j.cr AS DECIMAL(18,2)) AS amount
      FROM @j j WHERE j.d >= @from AND j.vt = 2 AND j.cr > 0;`
  },
  // Supplier payment history (same as supplierPaymentHistory in QbizoRepository.cs).
  supplierPaymentHistory: {
    params: p => range(p),
    sql: `${RU}
      -- Supplier payment history for [@from, @to] from Qbizo: every debit to a supplier account (Accounts Payable tree) other than a
      -- purchase return (VoucherType 4), newest first, with the account it was paid from (the credit line of the same voucher, a cash or
      -- bank account first): mode = Cash (Cash In Hand tree), Bank (Bank tree) or Other (journal / adjustment).
      DECLARE @end DATETIME = DATEADD(DAY, 1, CAST(@to AS DATE));
      DECLARE @g TABLE (GroupID INT PRIMARY KEY, root NVARCHAR(10));
      ;WITH t AS (SELECT GroupID, CASE GroupName WHEN N'Accounts Payable' THEN N'payable' WHEN N'Cash In Hand' THEN N'cash' ELSE N'bank' END AS root
                  FROM dbo.AccountGroups WHERE ISNULL(IsDeleted, 0) = 0 AND GroupName IN (N'Accounts Payable', N'Cash In Hand', N'Bank')
                  UNION ALL
                  SELECT c.GroupID, t.root FROM dbo.AccountGroups c JOIN t ON c.ParentID = t.GroupID WHERE ISNULL(c.IsDeleted, 0) = 0)
      INSERT INTO @g SELECT GroupID, MIN(root) FROM t GROUP BY GroupID;
      SELECT TOP 5000 CONVERT(VARCHAR(10), h.JournalDate, 120) AS date, a.AccountID AS supplier_id, LTRIM(RTRIM(a.Name)) AS supplier,
             h.VoucherName AS voucher, CAST(h.VoucherNumber AS NVARCHAR(60)) AS voucher_no, CAST(j.DebitAmount AS DECIMAL(18,2)) AS amount,
             ISNULL(c.mode, N'Other') AS mode, c.account AS paid_from,
             LEFT(LTRIM(RTRIM(ISNULL(NULLIF(j.Description, N''), h.Narration))), 300) AS narration
      FROM dbo.JournalDetails j
      JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID
      JOIN dbo.Accounts a ON a.AccountID = j.LedgerID AND ISNULL(a.IsDeleted, 0) = 0
      JOIN @g g ON g.GroupID = a.GroupID AND g.root = N'payable'
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(a2.Name)) AS account, CASE g2.root WHEN N'cash' THEN N'Cash' WHEN N'bank' THEN N'Bank' END AS mode
                   FROM dbo.JournalDetails j2 JOIN dbo.Accounts a2 ON a2.AccountID = j2.LedgerID LEFT JOIN @g g2 ON g2.GroupID = a2.GroupID
                   WHERE j2.JournalID = j.JournalID AND ISNULL(j2.CreditAmount, 0) > 0 AND j2.LedgerID <> j.LedgerID
                   ORDER BY CASE WHEN g2.root IN (N'cash', N'bank') THEN 0 ELSE 1 END, j2.CreditAmount DESC) c
      WHERE h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND h.JournalDate >= @from AND h.JournalDate < @end
        AND h.VoucherType <> 4 AND ISNULL(j.DebitAmount, 0) > 0
      ORDER BY h.JournalDate DESC, h.JournalID DESC;`
  },
  // Sales invoice analysis (same as salesInvoices in QbizoRepository.cs).
  salesInvoices: {
    params: p => range(p),
    sql: `${RU}
      -- Sales invoice analysis for [@from, @to] (bill date): every bill, deleted ones too (IsDeleted = 1; the inactive copies an edit
      -- leaves behind are not listed). Status Deleted / Edited (an older inactive copy with the same number exists) / Live.
      -- GP = bill total − cost (after the bill discount, as in "bill"); cash = PaymentDetails of a cash method (TypeID 1), bank = other
      -- methods, credit = CreditAmount; customer = the bill's account unless it is the walk-in account (General Customer / Cash Account),
      -- with phone and address from Persons (PartyName / PartyMobile first when typed on the bill). created = when it was keyed in;
      -- created_by / modified_by = Qbizo user (ids repeat per branch: the bill's branch first).
      DECLARE @end DATETIME = DATEADD(DAY, 1, CAST(@to AS DATE));
      SELECT TOP 20000 s.TransactionID AS id, s.VoucherNumber AS bill_no, CONVERT(CHAR(10), s.TransactionDate, 120) AS date,
             CONVERT(CHAR(5), s.TransactionDate, 108) AS time, CONVERT(CHAR(16), s.CreatedDate, 120) AS created,
             CONVERT(CHAR(16), s.ModifiedDate, 120) AS modified, LTRIM(RTRIM(u.UserName)) AS created_by, LTRIM(RTRIM(mu.UserName)) AS modified_by,
             CASE WHEN s.IsDeleted = 1 THEN 'Deleted' WHEN e.n > 0 THEN 'Edited' ELSE 'Live' END AS status,
             t.qty, t.lines, CAST(t.line_sales AS DECIMAL(18,2)) AS line_sales, CAST(s.TotalDiscount AS DECIMAL(18,2)) AS discount,
             CAST(s.BillDiscount AS DECIMAL(18,2)) AS bill_discount, CAST(s.GrandTotal AS DECIMAL(18,2)) AS total, CAST(t.cost AS DECIMAL(18,2)) AS cost,
             CAST(s.GrandTotal - t.cost AS DECIMAL(18,2)) AS gp,
             CAST(CASE WHEN s.GrandTotal <> 0 THEN (s.GrandTotal - t.cost) * 100.0 / s.GrandTotal END AS DECIMAL(9,1)) AS gp_pct,
             CAST(ISNULL(p.cash, 0) AS DECIMAL(18,2)) AS cash, CAST(ISNULL(p.bank, 0) AS DECIMAL(18,2)) AS bank,
             CAST(ISNULL(s.CreditAmount, 0) AS DECIMAL(18,2)) AS credit, p.methods AS paid_by,
             CASE WHEN ISNULL(p.cash, 0) > 0 AND ISNULL(p.bank, 0) > 0 THEN 'Cash + Bank' WHEN ISNULL(s.CreditAmount, 0) > 0 THEN 'Credit'
                  WHEN ISNULL(p.bank, 0) > 0 THEN 'Bank' WHEN ISNULL(p.cash, 0) > 0 THEN 'Cash'
                  WHEN ISNULL(s.BankAmount, 0) > 0 THEN 'Bank' WHEN ISNULL(s.CashAmount, 0) > 0 THEN 'Cash' ELSE 'Other' END AS pay_type,
             s.LedgerID AS customer_id,
             COALESCE(NULLIF(LTRIM(RTRIM(s.PartyName)), N''), CASE WHEN a.AccountID IS NOT NULL AND g.GroupName <> N'Cash In Hand' AND a.Name <> N'General Customer' THEN LTRIM(RTRIM(a.Name)) END) AS customer,
             COALESCE(NULLIF(LTRIM(RTRIM(s.PartyMobile)), N''), NULLIF(LTRIM(RTRIM(pr.Mobile)), N''), NULLIF(LTRIM(RTRIM(pr.Phone)), N'')) AS mobile,
             COALESCE(NULLIF(LTRIM(RTRIM(s.PartyAddress)), N''), NULLIF(LTRIM(RTRIM(pr.Address)), N'')) AS address,
             NULLIF(LTRIM(RTRIM(s.Remarks)), N'') AS remarks
      FROM dbo.SalesHeader s
      OUTER APPLY (SELECT SUM(x.Quantity) AS qty, COUNT(*) AS lines, ISNULL(SUM(x.NetTotal), 0) AS line_sales, ISNULL(SUM(x.NetTotal - x.Profit), 0) AS cost
                   FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) t
      OUTER APPLY (SELECT SUM(CASE WHEN pm.TypeID = 1 THEN pd.Amount END) AS cash, SUM(CASE WHEN ISNULL(pm.TypeID, 0) <> 1 THEN pd.Amount END) AS bank,
                          STUFF((SELECT DISTINCT ', ' + ISNULL(m2.Name, 'Other') FROM dbo.PaymentDetails d2 LEFT JOIN dbo.PaymentMethods m2 ON m2.PaymentMethodID = d2.PaymentMethodID
                                 WHERE d2.InvoiceTransactionID = s.TransactionID FOR XML PATH('')), 1, 2, '') AS methods
                   FROM dbo.PaymentDetails pd LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
                   WHERE pd.InvoiceTransactionID = s.TransactionID) p
      OUTER APPLY (SELECT COUNT(*) AS n FROM dbo.SalesHeader o
                   WHERE o.VoucherNumber = s.VoucherNumber AND o.VoucherID = s.VoucherID AND o.IsActive = 0 AND ISNULL(o.IsDeleted, 0) = 0 AND o.TransactionID < s.TransactionID) e
      LEFT JOIN dbo.Accounts a ON a.AccountID = s.LedgerID
      LEFT JOIN dbo.AccountGroups g ON g.GroupID = a.GroupID
      OUTER APPLY (SELECT TOP 1 x.Mobile, x.Phone, x.Address FROM dbo.Persons x WHERE x.LedgerID = s.LedgerID AND ISNULL(x.IsDeleted, 0) = 0) pr
      OUTER APPLY (SELECT TOP 1 x.UserName FROM dbo.Users x WHERE x.UserId = s.CreatedBy ORDER BY CASE WHEN x.BranchID = s.BranchID THEN 0 ELSE 1 END, ISNULL(x.IsDeleted, 0)) u
      OUTER APPLY (SELECT TOP 1 x.UserName FROM dbo.Users x WHERE x.UserId = s.ModifiedBy ORDER BY CASE WHEN x.BranchID = s.BranchID THEN 0 ELSE 1 END, ISNULL(x.IsDeleted, 0)) mu
      WHERE s.TransactionDate >= @from AND s.TransactionDate < @end
        AND ((s.IsActive = 1 AND ISNULL(s.IsDeleted, 0) = 0) OR s.IsDeleted = 1)
      ORDER BY s.TransactionDate DESC, s.TransactionID DESC;`
  },
  // Lines of one bill, deleted bills too (same as salesInvoiceLines in QbizoRepository.cs).
  salesInvoiceLines: {
    params: p => ({ id: int(p.id, 1, Number.MAX_SAFE_INTEGER, 1) }),
    sql: `${RU}
      -- Lines of one sales bill by Qbizo id, deleted bills too: item, qty, price, discount, total, cost, GP (before the bill discount).
      SELECT x.SlNo AS sl, x.ItemCode AS item_id, ISNULL(im.ItemName, x.ItemDescription) AS item, im.ItemCode AS code, x.Quantity AS qty,
             CAST(x.UnitPrice AS DECIMAL(18,2)) AS price, CAST(x.Discount AS DECIMAL(18,2)) AS discount, CAST(x.NetTotal AS DECIMAL(18,2)) AS total,
             CAST(x.NetTotal - x.Profit AS DECIMAL(18,2)) AS cost, CAST(x.Profit AS DECIMAL(18,2)) AS gp,
             CAST(CASE WHEN x.NetTotal <> 0 THEN x.Profit * 100.0 / x.NetTotal END AS DECIMAL(9,1)) AS gp_pct
      FROM dbo.SalesDetails x
      JOIN dbo.SalesHeader h ON h.TransactionID = x.TransactionID AND ((h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0) OR h.IsDeleted = 1)
      LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
      WHERE x.TransactionID = @id ORDER BY x.SlNo, x.TransactionDetailID;`
  },
  // One supplier's statement (same as supplierStatement in QbizoRepository.cs).
  supplierStatement: {
    params: p => ({ ...range(p), id: int(p.id, 1, 2147483647, 1) }),
    sql: `${RU}
      -- One supplier's statement (Qbizo account @id under Accounts Payable) for [@from, @to]: 1. supplier + owed before @from
      -- (opening balance + credit − debit) and owed at @to  2. entries in the period, oldest first (bill_id = the purchase /
      -- return TransactionID for purchaseBill, matched by voucher type, supplier and bill number, for purchases (2) / returns (4)).
      DECLARE @end DATETIME = DATEADD(DAY, 1, CAST(@to AS DATE));
      DECLARE @g TABLE (GroupID INT PRIMARY KEY);
      ;WITH t AS (SELECT GroupID FROM dbo.AccountGroups WHERE ISNULL(IsDeleted, 0) = 0 AND GroupName = N'Accounts Payable'
                  UNION ALL
                  SELECT c.GroupID FROM dbo.AccountGroups c JOIN t ON c.ParentID = t.GroupID WHERE ISNULL(c.IsDeleted, 0) = 0)
      INSERT INTO @g SELECT DISTINCT GroupID FROM t;
      DECLARE @j TABLE (d DATETIME, vt INT, vname NVARCHAR(100), vno NVARCHAR(60), dr DECIMAL(18,2), cr DECIMAL(18,2), nar NVARCHAR(300));
      INSERT INTO @j SELECT h.JournalDate, h.VoucherType, h.VoucherName, CAST(h.VoucherNumber AS NVARCHAR(60)),
             ISNULL(j.DebitAmount, 0), ISNULL(j.CreditAmount, 0), LEFT(LTRIM(RTRIM(ISNULL(NULLIF(j.Description, N''), h.Narration))), 300)
      FROM dbo.JournalDetails j JOIN dbo.JournalHeader h ON h.JournalID = j.JournalID
      WHERE j.LedgerID = @id AND h.IsActive = 1 AND ISNULL(h.IsDeleted, 0) = 0 AND h.JournalDate < @end;
      SELECT a.AccountID AS supplier_id, LTRIM(RTRIM(a.Name)) AS supplier,
             (SELECT TOP 1 COALESCE(NULLIF(LTRIM(RTRIM(p.Mobile)), N''), NULLIF(LTRIM(RTRIM(p.Phone)), N'')) FROM dbo.Persons p WHERE p.LedgerID = a.AccountID) AS phone,
             CAST(-ISNULL(a.OpeningBalance, 0) + ISNULL((SELECT SUM(cr - dr) FROM @j WHERE d < @from), 0) AS DECIMAL(18,2)) AS opening,
             CAST(-ISNULL(a.OpeningBalance, 0) + ISNULL((SELECT SUM(cr - dr) FROM @j), 0) AS DECIMAL(18,2)) AS closing
      FROM dbo.Accounts a JOIN @g g ON g.GroupID = a.GroupID WHERE a.AccountID = @id AND ISNULL(a.IsDeleted, 0) = 0;
      SELECT TOP 1000 CONVERT(VARCHAR(16), d, 120) AS date, vt, vname AS voucher, vno AS voucher_no,
             b.TransactionID AS bill_id, dr AS debit, cr AS credit, nar AS narration
      FROM @j x
      OUTER APPLY (SELECT TOP 1 m.TransactionID FROM dbo.StockMovement m
                   WHERE x.vt IN (2, 4) AND m.VoucherType = x.vt AND m.LedgerID = @id AND CAST(m.VoucherNumber AS NVARCHAR(60)) = x.vno
                     AND ISNULL(m.IsDeleted, 0) = 0) b
      WHERE x.d >= @from ORDER BY x.d, x.vno;`
  },
  // Reorder by supplier (same as QbizoRepository.cs "supplierReorder").
  supplierReorder: {
    params: p => ({ days: int(p.days, 7, 180, 30), within: int(p.within, 0, 90, 15), cover: int(p.cover, 7, 120, 30) }),
    sql: `${RU}
      -- Reorder by supplier: items out of stock, below their re-order level or running out within @within days at the average
      -- daily sales of the last @days, each under its cheapest supplier (lowest cost per base unit on that supplier's latest
      -- bill; same price: bought more recently). Suggested quantity = enough for @cover days of sales, less the stock.
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      DECLARE @start DATE = DATEADD(DAY, 1 - @days, @today);
      DECLARE @firstSale DATE = (SELECT CAST(MIN(TransactionDate) AS DATE) FROM dbo.StockMovement WHERE VoucherType = 1 AND ISNULL(IsDeleted, 0) = 0);
      DECLARE @effStart DATE = CASE WHEN @firstSale > @start THEN @firstSale ELSE @start END;
      DECLARE @effDays INT = CASE WHEN DATEDIFF(DAY, @effStart, @today) + 1 < 1 THEN 1 ELSE DATEDIFF(DAY, @effStart, @today) + 1 END;
      -- Design series: items named "<name> <number>" (SS NECKLACE 1, SS NECKLACE 2 …; spaces tidied, 1–4 digits) with at
      -- least 2 designs of the same name. A design bought on one purchase bill only is a one-off piece that will not come
      -- again: it is left out of the item list and counted in its series (set 2; set 3 = the designs).
      DECLARE @ser TABLE (ItemID BIGINT PRIMARY KEY, base NVARCHAR(400));
      INSERT @ser (ItemID, base)
      SELECT ItemID, RTRIM(LEFT(nm, LEN(nm) - p + 1))
      FROM (SELECT ItemID, nm, PATINDEX(N'%[^0-9]%', REVERSE(nm)) AS p
            FROM (SELECT ItemID, UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(ItemName, N'  ', N' '), N'  ', N' '), N'  ', N' ')))) AS nm
                  FROM dbo.ItemMaster WHERE IsActive = 1 AND IsDeleted = 0 AND ISNULL(Disabled, 0) = 0) a) b
      WHERE p BETWEEN 2 AND 5 AND LEN(nm) > p AND SUBSTRING(REVERSE(nm), p, 1) = N' '
        AND RTRIM(LEFT(nm, LEN(nm) - p + 1)) NOT LIKE N'% MRP' AND RTRIM(LEFT(nm, LEN(nm) - p + 1)) NOT LIKE N'% RS' AND RTRIM(LEFT(nm, LEN(nm) - p + 1)) NOT LIKE N'% RS.';   -- "MRP 10" is a price, not a design
      DELETE s FROM @ser s WHERE (SELECT COUNT(*) FROM @ser t WHERE t.base = s.base) < 2;
      DECLARE @oneoff TABLE (ItemID BIGINT PRIMARY KEY);
      INSERT @oneoff (ItemID)
      SELECT s.ItemID FROM @ser s
      WHERE (SELECT COUNT(DISTINCT m.TransactionID) FROM dbo.StockMovement m
             WHERE m.ItemID = s.ItemID AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0) <= 1;
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID),
      sw AS (SELECT ItemID, SUM(CASE WHEN VoucherType = 1 THEN BaseQuantity ELSE -BaseQuantity END) AS sold
             FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 AND VoucherType IN (1, 3) AND TransactionDate >= @effStart AND TransactionDate < DATEADD(DAY, 1, @today)
             GROUP BY ItemID),
      ls AS (SELECT ItemID, MAX(TransactionDate) AS last_sale FROM dbo.StockMovement WHERE ISNULL(IsDeleted, 0) = 0 AND VoucherType = 1 GROUP BY ItemID),
      pu AS (SELECT m.ItemID, m.LedgerID, m.TransactionDate, m.TransactionID, m.BaseQuantity, ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice) AS rate
             FROM dbo.StockMovement m WHERE m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0 AND m.LedgerID IS NOT NULL),
      sl AS (SELECT ItemID, LedgerID, rate, TransactionDate, BaseQuantity,
                    ROW_NUMBER() OVER (PARTITION BY ItemID, LedgerID ORDER BY TransactionDate DESC, TransactionID DESC) AS rn FROM pu),
      rk AS (SELECT ItemID, LedgerID, rate, TransactionDate, BaseQuantity,
                    ROW_NUMBER() OVER (PARTITION BY ItemID ORDER BY rate, TransactionDate DESC) AS price_rank,
                    ROW_NUMBER() OVER (PARTITION BY ItemID ORDER BY TransactionDate DESC) AS recent_rank,
                    COUNT(*) OVER (PARTITION BY ItemID) AS suppliers
             FROM sl WHERE rn = 1),
      x AS (SELECT im.ItemID, im.ItemCode, im.ItemName, im.BaseUnitID, im.ProductGrouptID, NULLIF(im.ReOrderLevel, 0) AS reorder_level,
                   ISNULL(st.stock, 0) AS stock, CASE WHEN ISNULL(sw.sold, 0) > 0 THEN sw.sold ELSE 0 END AS sold, ls.last_sale,
                   CASE WHEN ISNULL(sw.sold, 0) > 0 THEN sw.sold * 1.0 / @effDays ELSE 0 END AS avg_daily
            FROM dbo.ItemMaster im
            LEFT JOIN st ON st.ItemID = im.ItemID LEFT JOIN sw ON sw.ItemID = im.ItemID LEFT JOIN ls ON ls.ItemID = im.ItemID
            WHERE im.IsActive = 1 AND im.IsDeleted = 0 AND ISNULL(im.Disabled, 0) = 0
              AND EXISTS (SELECT 1 FROM rk WHERE rk.ItemID = im.ItemID)
                              AND NOT EXISTS (SELECT 1 FROM @oneoff o WHERE o.ItemID = im.ItemID)),
      y AS (SELECT x.*, CASE WHEN x.avg_daily > 0 THEN CASE WHEN x.stock <= 0 THEN 0 ELSE x.stock / x.avg_daily END END AS days_left,
                   CASE WHEN x.stock <= 0 THEN N'Out of stock'
                        WHEN x.avg_daily > 0 AND x.stock / x.avg_daily <= @within THEN N'Running out'
                        WHEN x.reorder_level IS NOT NULL AND x.stock <= x.reorder_level THEN N'Below re-order level' END AS status
            FROM x)
      SELECT b.LedgerID AS supplier_id, ISNULL(NULLIF(LTRIM(RTRIM(sp.PersonName)), N''), CONCAT(N'Ledger ', b.LedgerID)) AS supplier,
             COALESCE(NULLIF(LTRIM(RTRIM(sp.Mobile)), N''), NULLIF(LTRIM(RTRIM(sp.Phone)), N''), NULLIF(LTRIM(RTRIM(sp.ContactPhone)), N''), NULLIF(LTRIM(RTRIM(sp.WorkPhone)), N'')) AS phone,
             y.ItemID AS item_id, y.ItemCode AS code, y.ItemName AS item, pc.CategoryName AS category, pg.GroupName AS item_group, ISNULL(br.brand, N'GENERAL') AS brand, u.UnitCode AS unit,
             y.status, CAST(y.stock AS DECIMAL(18,3)) AS stock, CAST(y.reorder_level AS DECIMAL(18,3)) AS reorder_level,
             CAST(y.sold AS DECIMAL(18,3)) AS sold, @effDays AS period_days, CAST(y.avg_daily AS DECIMAL(18,3)) AS avg_daily,
             CAST(y.days_left AS DECIMAL(18,1)) AS days_left,
             CONVERT(CHAR(10), CASE WHEN y.avg_daily > 0 THEN DATEADD(DAY, CAST(FLOOR(ISNULL(y.days_left, 0)) AS INT), @today) END, 120) AS runout_date,
             CONVERT(CHAR(10), y.last_sale, 120) AS last_sale,
             CAST(CASE WHEN y.avg_daily > 0 THEN CASE WHEN CEILING(y.avg_daily * @cover - CASE WHEN y.stock > 0 THEN y.stock ELSE 0 END) > 0
                                                      THEN CEILING(y.avg_daily * @cover - CASE WHEN y.stock > 0 THEN y.stock ELSE 0 END) ELSE 0 END END AS DECIMAL(18,0)) AS suggested_qty,
             CAST(b.rate AS DECIMAL(18,2)) AS rate, CONVERT(CHAR(10), b.TransactionDate, 120) AS rate_date, CAST(b.BaseQuantity AS DECIMAL(18,3)) AS last_qty_here,
             b.suppliers,
             NULLIF(LTRIM(RTRIM(lsp.PersonName)), N'') AS last_supplier, CAST(l.rate AS DECIMAL(18,2)) AS last_rate, CONVERT(CHAR(10), l.TransactionDate, 120) AS last_purchase,
             CAST(CASE WHEN l.rate > b.rate THEN l.rate - b.rate ELSE 0 END AS DECIMAL(18,2)) AS saving_per_unit,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price
      FROM y
      JOIN rk b ON b.ItemID = y.ItemID AND b.price_rank = 1
      JOIN rk l ON l.ItemID = y.ItemID AND l.recent_rank = 1
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = b.LedgerID
      LEFT JOIN dbo.Persons lsp ON lsp.LedgerID = l.LedgerID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = y.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = y.BaseUnitID
      OUTER APPLY (SELECT TOP 1 LTRIM(RTRIM(gm.Name)) AS brand FROM dbo.ItemBatches ib2 JOIN dbo.GeneralMaster gm ON gm.GeneralMasterID = ib2.BrandID
                   WHERE ib2.ItemID = y.ItemID AND ib2.IsDeleted = 0 AND LTRIM(RTRIM(ISNULL(gm.Name, N''))) NOT IN (N'', N'GENERAL') ORDER BY ib2.ItemBatchID DESC) br
      OUTER APPLY (SELECT TOP 1 p.SalesPrice FROM dbo.ItemPrices p JOIN dbo.ItemBatches ib ON ib.ItemBatchID = p.ItemBatchID
                   WHERE ib.ItemID = y.ItemID AND ib.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = y.BaseUnitID
                   ORDER BY p.PriceCategoryID, ib.ItemBatchID DESC) pr
      WHERE y.status IS NOT NULL
      ORDER BY supplier, CASE y.status WHEN N'Out of stock' THEN 0 WHEN N'Running out' THEN 1 ELSE 2 END, y.days_left, y.ItemName;

      -- 2. design series: designs, pieces bought / sold / in stock, sales pace, suggested pieces to buy, last supplier
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID),
      pb AS (SELECT ItemID, SUM(BaseQuantity) AS bought, SUM(BaseQuantity * ISNULL(NULLIF(BaseUnitCost, 0), BaseUnitPrice)) AS cost, MAX(TransactionDate) AS last_buy
             FROM dbo.StockMovement WHERE VoucherType = 2 AND ISNULL(IsDeleted, 0) = 0 GROUP BY ItemID),
      sa AS (SELECT ItemID, SUM(CASE WHEN VoucherType = 1 THEN BaseQuantity ELSE -BaseQuantity END) AS sold_all,
                    SUM(CASE WHEN TransactionDate >= @effStart THEN CASE WHEN VoucherType = 1 THEN BaseQuantity ELSE -BaseQuantity END ELSE 0 END) AS sold_period,
                    MAX(CASE WHEN VoucherType = 1 THEN TransactionDate END) AS last_sale
             FROM dbo.StockMovement WHERE VoucherType IN (1, 3) AND ISNULL(IsDeleted, 0) = 0 AND TransactionDate < DATEADD(DAY, 1, @today) GROUP BY ItemID),
      mem AS (SELECT s.base, s.ItemID, pc.CategoryName AS category, pg.GroupName AS item_group,
                     CASE WHEN st.stock > 0 THEN st.stock ELSE 0 END AS stock, ISNULL(pb.bought, 0) AS bought, pb.cost, pb.last_buy,
                     CASE WHEN sa.sold_all > 0 THEN sa.sold_all ELSE 0 END AS sold_all,
                     CASE WHEN sa.sold_period > 0 THEN sa.sold_period ELSE 0 END AS sold_period, sa.last_sale,
                     CASE WHEN o.ItemID IS NULL THEN 0 ELSE 1 END AS oneoff
              FROM @ser s JOIN dbo.ItemMaster im ON im.ItemID = s.ItemID
              LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
              LEFT JOIN st ON st.ItemID = s.ItemID LEFT JOIN pb ON pb.ItemID = s.ItemID LEFT JOIN sa ON sa.ItemID = s.ItemID
              LEFT JOIN @oneoff o ON o.ItemID = s.ItemID),
      g AS (SELECT base, MIN(category) AS category, MIN(item_group) AS item_group, COUNT(*) AS designs,
                   SUM(CASE WHEN stock > 0 THEN 1 ELSE 0 END) AS designs_in_stock, SUM(oneoff) AS oneoff_designs,
                   SUM(bought) AS bought, SUM(sold_all) AS sold_all, SUM(stock) AS stock, SUM(sold_period) AS sold,
                   SUM(cost) / NULLIF(SUM(CASE WHEN cost IS NOT NULL THEN bought END), 0) AS avg_rate, MAX(last_buy) AS last_buy, MAX(last_sale) AS last_sale
            FROM mem GROUP BY base),
      h AS (SELECT g.*, g.sold * 1.0 / @effDays AS avg_daily,
                   CASE WHEN g.sold > 0 THEN g.stock / (g.sold * 1.0 / @effDays) END AS days_left FROM g WHERE g.bought > 0),
      k AS (SELECT h.*, CASE WHEN h.stock <= 0 THEN N'Out of stock'
                             WHEN h.avg_daily > 0 AND h.days_left <= @within THEN N'Running out'
                             WHEN h.stock * 5 <= h.bought THEN N'Few left' END AS status FROM h)
      SELECT k.base AS series, k.category, k.item_group, k.designs, k.designs_in_stock, k.oneoff_designs,
             CAST(k.bought AS DECIMAL(18,0)) AS bought, CAST(k.sold_all AS DECIMAL(18,0)) AS sold_all, CAST(k.stock AS DECIMAL(18,0)) AS stock,
             CAST(k.sold AS DECIMAL(18,0)) AS sold, @effDays AS period_days, CAST(k.avg_daily AS DECIMAL(18,3)) AS avg_daily,
             CAST(k.days_left AS DECIMAL(18,1)) AS days_left, k.status,
             CAST(CASE WHEN k.avg_daily > 0 AND CEILING(k.avg_daily * @cover - k.stock) > 0 THEN CEILING(k.avg_daily * @cover - k.stock) END AS DECIMAL(18,0)) AS suggested_qty,
             CAST(k.avg_rate AS DECIMAL(18,2)) AS avg_rate, CONVERT(CHAR(10), k.last_buy, 120) AS last_purchase, CONVERT(CHAR(10), k.last_sale, 120) AS last_sale,
             lp.LedgerID AS supplier_id, NULLIF(LTRIM(RTRIM(sp.PersonName)), N'') AS supplier,
             COALESCE(NULLIF(LTRIM(RTRIM(sp.Mobile)), N''), NULLIF(LTRIM(RTRIM(sp.Phone)), N''), NULLIF(LTRIM(RTRIM(sp.ContactPhone)), N''), NULLIF(LTRIM(RTRIM(sp.WorkPhone)), N'')) AS phone
      FROM k
      OUTER APPLY (SELECT TOP 1 m.LedgerID FROM dbo.StockMovement m JOIN @ser s2 ON s2.ItemID = m.ItemID
                   WHERE s2.base = k.base AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0 AND m.LedgerID IS NOT NULL
                   ORDER BY m.TransactionDate DESC, m.TransactionID DESC) lp
      LEFT JOIN dbo.Persons sp ON sp.LedgerID = lp.LedgerID
      ORDER BY CASE k.status WHEN N'Out of stock' THEN 0 WHEN N'Running out' THEN 1 WHEN N'Few left' THEN 2 ELSE 3 END, k.sold DESC, k.base;

      -- 3. the designs of each series
      ;WITH st AS (SELECT b.ItemID, SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.IsDeleted = 0 GROUP BY b.ItemID),
      pb AS (SELECT ItemID, SUM(BaseQuantity) AS bought, MAX(TransactionDate) AS last_buy FROM dbo.StockMovement WHERE VoucherType = 2 AND ISNULL(IsDeleted, 0) = 0 GROUP BY ItemID),
      sa AS (SELECT ItemID, SUM(CASE WHEN VoucherType = 1 THEN BaseQuantity ELSE -BaseQuantity END) AS sold_all, MAX(CASE WHEN VoucherType = 1 THEN TransactionDate END) AS last_sale
             FROM dbo.StockMovement WHERE VoucherType IN (1, 3) AND ISNULL(IsDeleted, 0) = 0 GROUP BY ItemID)
      SELECT s.base AS series, s.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item,
             CAST(CASE WHEN st.stock > 0 THEN st.stock ELSE 0 END AS DECIMAL(18,0)) AS stock, CAST(ISNULL(pb.bought, 0) AS DECIMAL(18,0)) AS bought,
             CAST(CASE WHEN sa.sold_all > 0 THEN sa.sold_all ELSE 0 END AS DECIMAL(18,0)) AS sold_all,
             CONVERT(CHAR(10), pb.last_buy, 120) AS last_purchase, CONVERT(CHAR(10), sa.last_sale, 120) AS last_sale,
             CASE WHEN o.ItemID IS NULL THEN 0 ELSE 1 END AS oneoff
      FROM @ser s JOIN dbo.ItemMaster im ON im.ItemID = s.ItemID
      LEFT JOIN st ON st.ItemID = s.ItemID LEFT JOIN pb ON pb.ItemID = s.ItemID LEFT JOIN sa ON sa.ItemID = s.ItemID
      LEFT JOIN @oneoff o ON o.ItemID = s.ItemID
      WHERE ISNULL(pb.bought, 0) > 0
      ORDER BY s.base, CASE WHEN st.stock > 0 THEN 0 ELSE 1 END, LEN(im.ItemName), im.ItemName;
`,
  },
  itemDetail: {
    params: p => ({ id: int(p.id, 1, Number.MAX_SAFE_INTEGER, 0) }),
    sql: `${RU}
      DECLARE @today DATE = CAST(GETDATE() AS DATE);
      DECLARE @batch BIGINT = (SELECT TOP 1 ItemBatchID FROM dbo.ItemBatches WHERE ItemID = @id AND IsDeleted = 0 ORDER BY ItemBatchID DESC);
      -- 1. the item
      ;WITH st AS (SELECT SUM(CASE WHEN w.Name = N'Damage' THEN 0 ELSE ws.Stock END) AS stock, SUM(CASE WHEN w.Name = N'Damage' THEN ws.Stock ELSE 0 END) AS damage
                   FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
                   WHERE b.ItemID = @id AND b.IsDeleted = 0),
      mv AS (SELECT MAX(CASE WHEN VoucherType = 1 THEN TransactionDate END) AS last_sale,
                    SUM(CASE WHEN TransactionDate >= DATEADD(DAY, -29, @today) THEN CASE VoucherType WHEN 1 THEN BaseQuantity WHEN 3 THEN -BaseQuantity ELSE 0 END ELSE 0 END) AS sold30,
                    SUM(CASE WHEN TransactionDate >= DATEADD(DAY, -89, @today) THEN CASE VoucherType WHEN 1 THEN BaseQuantity WHEN 3 THEN -BaseQuantity ELSE 0 END ELSE 0 END) AS sold90,
                    SUM(CASE VoucherType WHEN 1 THEN BaseQuantity WHEN 3 THEN -BaseQuantity ELSE 0 END) AS sold_total,
                    SUM(CASE WHEN VoucherType = 2 THEN BaseQuantity ELSE 0 END) AS purchased_total
             FROM dbo.StockMovement WHERE ItemID = @id AND ISNULL(IsDeleted, 0) = 0),
      lp AS (SELECT TOP 1 m.TransactionDate, m.BaseQuantity, m.BaseUnitPrice, m.VoucherNumber, m.LedgerID FROM dbo.StockMovement m
             WHERE m.ItemID = @id AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0 ORDER BY m.TransactionDate DESC, m.TransactionID DESC)
      SELECT im.ItemID AS item_id, im.ItemCode AS code, im.ItemName AS item,
             NULLIF(LTRIM(RTRIM(im.Description)), N'') AS description, NULLIF(LTRIM(RTRIM(im.Description1)), N'') AS description1,
             NULLIF(LTRIM(RTRIM(im.Description2)), N'') AS description2, NULLIF(LTRIM(RTRIM(im.Alias)), N'') AS alias,
             NULLIF(LTRIM(RTRIM(im.PartNo)), N'') AS part_no, NULLIF(LTRIM(RTRIM(im.ManufacturerItemCode)), N'') AS mfr_code,
             NULLIF(LTRIM(RTRIM(im.HSNCode)), N'') AS hsn, pc.CategoryName AS category, pg.GroupName AS item_group,
             u.UnitCode AS unit, u.UnitDescription AS unit_name,
             CAST(NULLIF(im.ReOrderLevel, 0) AS DECIMAL(18,3)) AS reorder_level, CAST(NULLIF(im.ReOrderQty, 0) AS DECIMAL(18,3)) AS reorder_qty,
             CAST(NULLIF(im.StockMin, 0) AS DECIMAL(18,3)) AS stock_min, CAST(NULLIF(im.StockMax, 0) AS DECIMAL(18,3)) AS stock_max,
             CAST(im.IsActive AS INT) AS is_active, CAST(ISNULL(im.Disabled, 0) AS INT) AS disabled, CAST(ISNULL(im.HideInPOS, 0) AS INT) AS hide_in_pos,
             CONVERT(CHAR(10), im.CreatedDate, 120) AS created,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(NULLIF(pr.MRP, 0) AS DECIMAL(18,2)) AS mrp, CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price,
             CAST(CASE WHEN pr.SalesPrice > 0 AND pr.PurchasePrice > 0 THEN (pr.SalesPrice - pr.PurchasePrice) * 100 / pr.SalesPrice END AS DECIMAL(9,2)) AS gp_pct,
             CAST(ISNULL(st.stock, 0) AS DECIMAL(18,3)) AS stock, CAST(ISNULL(st.damage, 0) AS DECIMAL(18,3)) AS damage,
             CAST(ISNULL(st.stock, 0) * ISNULL(pr.PurchasePrice, 0) AS DECIMAL(18,2)) AS stock_cost,
             CAST(ISNULL(st.stock, 0) * ISNULL(pr.SalesPrice, 0) AS DECIMAL(18,2)) AS stock_value,
             CONVERT(VARCHAR(16), mv.last_sale, 120) AS last_sale,
             CAST(ISNULL(mv.sold30, 0) AS DECIMAL(18,3)) AS sold30, CAST(ISNULL(mv.sold90, 0) AS DECIMAL(18,3)) AS sold90,
             CAST(ISNULL(mv.sold_total, 0) AS DECIMAL(18,3)) AS sold_total, CAST(ISNULL(mv.purchased_total, 0) AS DECIMAL(18,3)) AS purchased_total,
             CAST(CASE WHEN mv.sold30 > 0 THEN ISNULL(st.stock, 0) * 30 / mv.sold30 END AS DECIMAL(18,0)) AS days_cover,
             CONVERT(CHAR(10), lp.TransactionDate, 120) AS last_purchase, CAST(lp.BaseQuantity AS DECIMAL(18,3)) AS last_purchase_qty,
             CAST(lp.BaseUnitPrice AS DECIMAL(18,2)) AS last_purchase_rate, lp.VoucherNumber AS last_purchase_no,
             NULLIF(LTRIM(RTRIM(sup.PersonName)), N'') AS supplier
      FROM dbo.ItemMaster im
      CROSS JOIN st CROSS JOIN mv
      LEFT JOIN lp ON 1 = 1
      LEFT JOIN dbo.Persons sup ON sup.LedgerID = lp.LedgerID
      LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
      LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
      LEFT JOIN dbo.Units u ON u.UnitID = im.BaseUnitID
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice, p.MRP FROM dbo.ItemPrices p JOIN dbo.ItemBatches b ON b.ItemBatchID = p.ItemBatchID
                   WHERE b.ItemID = im.ItemID AND b.IsDeleted = 0 AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID
                   ORDER BY p.PriceCategoryID, b.ItemBatchID DESC) pr
      WHERE im.ItemID = @id AND im.IsDeleted = 0;
      -- 2. stock per warehouse
      SELECT ISNULL(w.Name, CONCAT(N'Warehouse ', ws.WarehouseID)) AS warehouse, CAST(SUM(ws.Stock) AS DECIMAL(18,3)) AS stock
      FROM dbo.WarehouseStocks ws JOIN dbo.ItemBatches b ON b.ItemBatchID = ws.ItemBatchID LEFT JOIN dbo.Warehouse w ON w.WarehouseID = ws.WarehouseID
      WHERE b.ItemID = @id AND b.IsDeleted = 0
      GROUP BY ws.WarehouseID, w.Name ORDER BY ws.WarehouseID;
      -- 3. batches (newest first): base-unit standard price and stock of each
      SELECT b.ItemBatchID AS batch_id, NULLIF(LTRIM(RTRIM(b.BatchNo)), N'') AS batch_no, NULLIF(LTRIM(RTRIM(b.EANBarcode)), N'') AS ean,
             b.SystemBarcode AS system_barcode, CONVERT(CHAR(10), b.ExpiryDate, 120) AS expiry, CONVERT(CHAR(10), b.LastPurchaseDate, 120) AS last_purchase,
             CAST(pr.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(NULLIF(pr.MRP, 0) AS DECIMAL(18,2)) AS mrp, CAST(pr.PurchasePrice AS DECIMAL(18,2)) AS purchase_price,
             CAST(ISNULL(s.stock, 0) AS DECIMAL(18,3)) AS stock
      FROM dbo.ItemBatches b
      JOIN dbo.ItemMaster im ON im.ItemID = b.ItemID
      OUTER APPLY (SELECT TOP 1 p.SalesPrice, p.PurchasePrice, p.MRP FROM dbo.ItemPrices p
                   WHERE p.ItemBatchID = b.ItemBatchID AND p.IsDeleted = 0 AND p.UnitID = im.BaseUnitID ORDER BY p.PriceCategoryID) pr
      OUTER APPLY (SELECT SUM(ws.Stock) AS stock FROM dbo.WarehouseStocks ws WHERE ws.ItemBatchID = b.ItemBatchID) s
      WHERE b.ItemID = @id AND b.IsDeleted = 0
      ORDER BY b.ItemBatchID DESC;
      -- 4. prices of the newest batch: every unit and price list
      SELECT ISNULL(u.UnitCode, N'Base') AS unit, pcat.PriceCategoryName AS price_list,
             CAST(p.SalesPrice AS DECIMAL(18,2)) AS sell_price, CAST(NULLIF(p.MRP, 0) AS DECIMAL(18,2)) AS mrp,
             CAST(p.PurchasePrice AS DECIMAL(18,2)) AS purchase_price, CAST(NULLIF(p.DiscountPerc, 0) AS DECIMAL(9,2)) AS discount_pct
      FROM dbo.ItemPrices p
      LEFT JOIN dbo.Units u ON u.UnitID = p.UnitID
      LEFT JOIN dbo.PriceCategory pcat ON pcat.PriceCategoryID = p.PriceCategoryID
      WHERE p.ItemBatchID = @batch AND p.IsDeleted = 0
      ORDER BY p.PriceCategoryID, p.UnitID;
      -- 5. barcodes
      SELECT DISTINCT LTRIM(RTRIM(x.Barcode)) AS barcode, u.UnitCode AS unit
      FROM dbo.ItemBarcodes x LEFT JOIN dbo.Units u ON u.UnitID = x.UnitID
      WHERE x.ItemID = @id AND x.IsDeleted = 0 AND ISNULL(x.Barcode, '') <> '';
      -- 6. sales per month, last 6 months (bills, as on the bill: quantity in the unit sold)
      SELECT CONVERT(CHAR(7), h.TransactionDate, 120) AS month, CAST(SUM(x.Quantity) AS DECIMAL(18,3)) AS qty,
             CAST(SUM(x.NetTotal) AS DECIMAL(18,2)) AS sales, CAST(SUM(x.Profit) AS DECIMAL(18,2)) AS profit, COUNT(DISTINCT x.TransactionID) AS bills
      FROM dbo.SalesDetails x
      JOIN dbo.SalesHeader h ON h.TransactionID = x.TransactionID AND h.IsActive = 1 AND h.IsDeleted = 0
      WHERE x.ItemCode = @id AND h.TransactionDate >= DATEADD(MONTH, -5, DATEFROMPARTS(YEAR(@today), MONTH(@today), 1))
      GROUP BY CONVERT(CHAR(7), h.TransactionDate, 120) ORDER BY month DESC;
      -- 7. latest 20 stock movements (+ in, - out, base units)
      SELECT TOP 20 CONVERT(VARCHAR(16), m.TransactionDate, 120) AS date, ISNULL(m.VoucherName, CONCAT(N'Type ', m.VoucherType)) AS type,
             m.VoucherNumber AS no, CAST(CASE WHEN m.TransactionType IN (1, 3) THEN m.BaseQuantity ELSE -m.BaseQuantity END AS DECIMAL(18,3)) AS qty,
             CAST(m.BaseUnitPrice AS DECIMAL(18,2)) AS rate, NULLIF(LTRIM(RTRIM(pp.PersonName)), N'') AS party
      FROM dbo.StockMovement m
      LEFT JOIN dbo.Persons pp ON pp.LedgerID = m.LedgerID
      WHERE m.ItemID = @id AND ISNULL(m.IsDeleted, 0) = 0
      ORDER BY m.TransactionDate DESC, m.TransactionID DESC;
      -- 8. suppliers compared: every supplier this item was bought from, rate = cost per base unit (after discount) of
      --    their latest bill; suggested = lowest latest rate (ties: bought more recently)
      ;WITH pu AS (SELECT m.LedgerID, m.TransactionDate, m.TransactionID, m.BaseQuantity,
                          ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice) AS rate
                   FROM dbo.StockMovement m
                   WHERE m.ItemID = @id AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0 AND m.LedgerID IS NOT NULL),
      ag AS (SELECT LedgerID, COUNT(*) AS purchases, SUM(BaseQuantity) AS qty, MIN(rate) AS min_rate, MAX(rate) AS max_rate,
                    SUM(BaseQuantity * rate) / NULLIF(SUM(BaseQuantity), 0) AS avg_rate, MIN(TransactionDate) AS first_date, MAX(TransactionDate) AS last_date
             FROM pu GROUP BY LedgerID),
      la AS (SELECT LedgerID, rate, BaseQuantity AS qty, ROW_NUMBER() OVER (PARTITION BY LedgerID ORDER BY TransactionDate DESC, TransactionID DESC) AS rn FROM pu),
      x AS (SELECT ag.*, la.rate AS last_rate, la.qty AS last_qty,
                   ROW_NUMBER() OVER (ORDER BY la.rate, ag.last_date DESC) AS price_rank,
                   MIN(la.rate) OVER () AS best_rate, COUNT(*) OVER () AS suppliers,
                   MAX(ag.last_date) OVER () AS latest_date
            FROM ag JOIN la ON la.LedgerID = ag.LedgerID AND la.rn = 1)
      SELECT x.LedgerID AS supplier_id, ISNULL(NULLIF(LTRIM(RTRIM(p.PersonName)), N''), CONCAT(N'Ledger ', x.LedgerID)) AS supplier,
             COALESCE(NULLIF(LTRIM(RTRIM(p.Mobile)), N''), NULLIF(LTRIM(RTRIM(p.Phone)), N''), NULLIF(LTRIM(RTRIM(p.ContactPhone)), N''), NULLIF(LTRIM(RTRIM(p.WorkPhone)), N'')) AS phone,
             x.purchases, CAST(x.qty AS DECIMAL(18,3)) AS qty,
             CAST(x.last_rate AS DECIMAL(18,2)) AS last_rate, CAST(x.last_qty AS DECIMAL(18,3)) AS last_qty,
             CAST(x.min_rate AS DECIMAL(18,2)) AS min_rate, CAST(x.max_rate AS DECIMAL(18,2)) AS max_rate, CAST(x.avg_rate AS DECIMAL(18,2)) AS avg_rate,
             CONVERT(CHAR(10), x.first_date, 120) AS first_purchase, CONVERT(CHAR(10), x.last_date, 120) AS last_purchase,
             x.price_rank, x.suppliers,
             CAST(CASE WHEN x.suppliers > 1 AND x.price_rank = 1 THEN 1 ELSE 0 END AS INT) AS suggested,
             CAST(CASE WHEN x.last_date = x.latest_date THEN 1 ELSE 0 END AS INT) AS latest,
             CAST(x.last_rate - x.best_rate AS DECIMAL(18,2)) AS above_best,
             CAST(CASE WHEN x.best_rate > 0 THEN (x.last_rate - x.best_rate) * 100 / x.best_rate END AS DECIMAL(9,2)) AS above_best_pct
      FROM x LEFT JOIN dbo.Persons p ON p.LedgerID = x.LedgerID
      ORDER BY x.price_rank;
      -- 9. purchase history: latest 30 purchase lines (base units, cost per base unit)
      SELECT TOP 30 CONVERT(CHAR(10), m.TransactionDate, 120) AS date, m.VoucherNumber AS no, m.LedgerID AS supplier_id,
             ISNULL(NULLIF(LTRIM(RTRIM(pp.PersonName)), N''), N'—') AS supplier, CAST(m.BaseQuantity AS DECIMAL(18,3)) AS qty,
             CAST(ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice) AS DECIMAL(18,2)) AS rate,
             CAST(m.BaseQuantity * ISNULL(NULLIF(m.BaseUnitCost, 0), m.BaseUnitPrice) AS DECIMAL(18,2)) AS amount
      FROM dbo.StockMovement m
      LEFT JOIN dbo.Persons pp ON pp.LedgerID = m.LedgerID
      WHERE m.ItemID = @id AND m.VoucherType = 2 AND ISNULL(m.IsDeleted, 0) = 0
      ORDER BY m.TransactionDate DESC, m.TransactionID DESC;
`,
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
    if (args.within != null) req.input('within', sql.Int, args.within);
    if (args.cover != null) req.input('cover', sql.Int, args.cover);
    if (args.maxdays != null) req.input('maxdays', sql.Int, args.maxdays);
    if (!args.words && args.exact != null) req.input('exact', sql.NVarChar(100), args.exact);
    if (args.words) {
      args.words.forEach((w, i) => req.input(`w${i + 1}`, sql.NVarChar(210), w));
      req.input('exact', sql.NVarChar(100), args.exact);
      req.input('prefix', sql.NVarChar(210), args.prefix);
    }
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
