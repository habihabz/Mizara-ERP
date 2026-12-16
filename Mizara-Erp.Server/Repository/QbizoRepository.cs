using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Data;
using System.Globalization;
using System.Text.Json;

namespace Mizara_Erp.Server.Repository
{
    /// <summary>
    /// Offline ERP (Qbizo) reports, read from the shop's Qbizo SQL Server over the WireGuard tunnel.
    /// Same reports and rules as mizara-erp.desktop/src/qbizo.js (keep the two in step):
    ///  * the page asks for a NAMED report with typed params; it never sends SQL;
    ///  * every query is a read-only SELECT at READ UNCOMMITTED so it can never block billing at the counter;
    ///  * connection string ConnectionStrings:QbizoConnectionStr (prod: env ConnectionStrings__QbizoConnectionStr),
    ///    a read-only login (db_datareader on MIZARA); a database ending in _TEST is refused;
    ///  * results are cached for a short time so many users refreshing do not load the shop server.
    /// </summary>
    public class QbizoRepository : IQbizo
    {
        private readonly DBContext db;
        private readonly IMemoryCache cache;
        private readonly string? connStr;
        private static readonly TimeSpan CacheFor = TimeSpan.FromMinutes(2);

        public QbizoRepository(DBContext _db, IConfiguration config, IMemoryCache _cache)
        {
            db = _db;
            cache = _cache;
            connStr = BuildConnectionString(config.GetConnectionString("QbizoConnectionStr"));
        }

        private static string? BuildConnectionString(string? raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            var b = new SqlConnectionStringBuilder(raw)
            {
                ApplicationIntent = ApplicationIntent.ReadOnly,
                ApplicationName = "Mizara ERP Server (Qbizo reports, read-only)",
                MaxPoolSize = 5,
            };
            if (b.ConnectTimeout > 10 || b.ConnectTimeout <= 0) b.ConnectTimeout = 8;
            if (string.IsNullOrWhiteSpace(b.DataSource) || string.IsNullOrWhiteSpace(b.InitialCatalog)) return null;
            if (b.InitialCatalog.EndsWith("_TEST", StringComparison.OrdinalIgnoreCase)) return null;
            return b.ConnectionString;
        }

        public QbizoStatus getStatus()
        {
            if (connStr == null) return new QbizoStatus { configured = false };
            var b = new SqlConnectionStringBuilder(connStr);
            return new QbizoStatus { configured = true, server = b.DataSource, database = b.InitialCatalog };
        }

        /// <summary>Active user whose role has the qbizo-reports menu, or an admin (dbo.checkQbizoAccess).</summary>
        public bool hasAccess(string username)
        {
            if (string.IsNullOrWhiteSpace(username)) return false;
            var cn = db.Database.GetDbConnection();
            var wasOpen = cn.State == ConnectionState.Open;
            if (!wasOpen) cn.Open();
            try
            {
                using var cmd = cn.CreateCommand();
                cmd.CommandText = "dbo.checkQbizoAccess";
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.Parameters.Add(new SqlParameter("@username", SqlDbType.NVarChar, 100) { Value = username });
                return Convert.ToString(cmd.ExecuteScalar()) == "Y";
            }
            finally { if (!wasOpen) cn.Close(); }
        }

        // ───────────────────────── params ─────────────────────────
        private sealed class Args { public DateTime? from; public DateTime? to; public int? limit; public long? id; public int? days; }
        private sealed class BadParams(string m) : Exception(m);

        private static string? Str(Dictionary<string, JsonElement> p, string k) =>
            p.TryGetValue(k, out var v) ? v.ValueKind switch { JsonValueKind.String => v.GetString(), JsonValueKind.Number => v.GetRawText(), _ => null } : null;

        private static long? Num(Dictionary<string, JsonElement> p, string k) =>
            long.TryParse(Str(p, k), NumberStyles.Integer, CultureInfo.InvariantCulture, out var n) ? n : null;

        private static int Clamp(long? v, int min, int max, int def) => v == null ? def : (int)Math.Min(max, Math.Max(min, v.Value));

        private static DateTime DateParam(Dictionary<string, JsonElement> p, string k, string label)
        {
            var s = Str(p, k) ?? "";
            if (s.Length != 10 || !DateTime.TryParseExact(s, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d))
                throw new BadParams($"Invalid {label}");
            return d;
        }

        private static Args Range(Dictionary<string, JsonElement> p)
        {
            var from = DateParam(p, "from", "from date");
            var to = DateParam(p, "to", "to date");
            if (to < from) throw new BadParams("\"To\" date is before \"From\" date");
            if ((to - from).TotalDays > 800) throw new BadParams("Choose at most about 2 years");
            return new Args { from = from, to = to };
        }

        // ───────────────────────── reports ─────────────────────────
        private const string RU = "SET NOCOUNT ON; SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;";
        // active bills / returns in [@from, @to]
        private const string S = "s AS (SELECT * FROM dbo.SalesHeader WHERE IsActive = 1 AND IsDeleted = 0 AND TransactionDate >= @from AND TransactionDate < DATEADD(DAY, 1, @to))";
        private const string R = "r AS (SELECT * FROM dbo.SalesReturnHeader WHERE IsActive = 1 AND IsDeleted = 0 AND TransactionDate >= @from AND TransactionDate < DATEADD(DAY, 1, @to))";

        private static readonly Dictionary<string, (Func<Dictionary<string, JsonElement>, Args> args, string sql)> Reports = new()
        {
            // KPI cards for a period.
            ["summary"] = (Range, $"""
                {RU}
                ;WITH {S}, {R}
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
                       (SELECT CONVERT(VARCHAR(16), MAX(TransactionDate), 120) FROM dbo.SalesHeader WHERE IsActive = 1 AND IsDeleted = 0) AS last_bill
                """),

            // One row per day: bills, sales, returns, net, profit, cash / bank.
            ["daily"] = (Range, $"""
                {RU}
                ;WITH {S}, {R},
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
                ORDER BY dd.d
                """),

            // One row per month for the last N months up to @to.
            ["monthly"] = (p =>
            {
                var to = DateParam(p, "to", "to date");
                var months = Clamp(Num(p, "months"), 1, 36, 12);
                return new Args { from = new DateTime(to.Year, to.Month, 1).AddMonths(-(months - 1)), to = to };
            }, $"""
                {RU}
                ;WITH {S}, {R},
                a AS (SELECT CONVERT(CHAR(7), TransactionDate, 120) AS m, COUNT(*) AS bills, SUM(GrandTotal) AS sales,
                             SUM(TotalDiscount) AS discount, COUNT(DISTINCT CAST(TransactionDate AS DATE)) AS days FROM s GROUP BY CONVERT(CHAR(7), TransactionDate, 120)),
                p AS (SELECT CONVERT(CHAR(7), s.TransactionDate, 120) AS m, SUM(x.Profit) AS profit, SUM(x.Quantity) AS qty FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
                      GROUP BY CONVERT(CHAR(7), s.TransactionDate, 120)),
                rt AS (SELECT CONVERT(CHAR(7), TransactionDate, 120) AS m, SUM(GrandTotal) AS returns FROM r GROUP BY CONVERT(CHAR(7), TransactionDate, 120)),
                mm AS (SELECT m FROM a UNION SELECT m FROM rt)
                SELECT mm.m AS month, ISNULL(a.bills, 0) AS bills, ISNULL(p.qty, 0) AS qty, ISNULL(a.sales, 0) AS sales, ISNULL(a.discount, 0) AS discount,
                       ISNULL(rt.returns, 0) AS returns, ISNULL(a.sales, 0) - ISNULL(rt.returns, 0) AS net_sales, ISNULL(p.profit, 0) AS profit, ISNULL(a.days, 0) AS days
                FROM mm LEFT JOIN a ON a.m = mm.m LEFT JOIN p ON p.m = mm.m LEFT JOIN rt ON rt.m = mm.m
                ORDER BY mm.m
                """),

            // Busy hours and weekdays (Monday = 0): two result sets.
            ["pattern"] = (Range, $"""
                {RU}
                ;WITH {S}
                SELECT DATEPART(HOUR, TransactionDate) AS hour, COUNT(*) AS bills, SUM(GrandTotal) AS sales FROM s GROUP BY DATEPART(HOUR, TransactionDate) ORDER BY hour;
                ;WITH {S}
                SELECT (DATEPART(WEEKDAY, TransactionDate) + @@DATEFIRST - 2) % 7 AS wd, COUNT(*) AS bills, SUM(GrandTotal) AS sales,
                       COUNT(DISTINCT CAST(TransactionDate AS DATE)) AS days
                FROM s GROUP BY (DATEPART(WEEKDAY, TransactionDate) + @@DATEFIRST - 2) % 7 ORDER BY wd
                """),

            // Best sellers.
            ["topItems"] = (p => { var a = Range(p); a.limit = Clamp(Num(p, "limit"), 5, 500, 50); return a; }, $"""
                {RU}
                ;WITH {S}
                SELECT TOP (@limit) x.ItemCode AS item_id, MAX(im.ItemCode) AS code, ISNULL(MAX(im.ItemName), MAX(x.ItemDescription)) AS item,
                       MAX(pg.GroupName) AS item_group, MAX(pc.CategoryName) AS category,
                       SUM(x.Quantity) AS qty, SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit, COUNT(DISTINCT x.TransactionID) AS bills
                FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
                LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
                LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
                LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
                GROUP BY x.ItemCode ORDER BY SUM(x.NetTotal) DESC
                """),

            // Sales by category and product group.
            ["groups"] = (Range, $"""
                {RU}
                ;WITH {S}
                SELECT ISNULL(pc.CategoryName, 'Other') AS category, ISNULL(pg.GroupName, 'Other') AS item_group,
                       SUM(x.Quantity) AS qty, SUM(x.NetTotal) AS sales, SUM(x.Profit) AS profit, COUNT(DISTINCT x.TransactionID) AS bills
                FROM s JOIN dbo.SalesDetails x ON x.TransactionID = s.TransactionID
                LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
                LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
                LEFT JOIN dbo.ProductCategory pc ON pc.CategoryID = pg.CategoryID
                GROUP BY pc.CategoryName, pg.GroupName ORDER BY sales DESC
                """),

            // Payment methods.
            ["payments"] = (Range, $"""
                {RU}
                ;WITH {S}
                SELECT ISNULL(pm.Name, 'Other') AS method, CASE WHEN pm.TypeID = 1 THEN 'Cash' ELSE 'Bank / UPI / Card' END AS kind,
                       COUNT(DISTINCT pd.InvoiceTransactionID) AS bills, SUM(pd.Amount) AS amount
                FROM s JOIN dbo.PaymentDetails pd ON pd.InvoiceTransactionID = s.TransactionID
                LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
                GROUP BY pm.Name, pm.TypeID ORDER BY amount DESC
                """),

            // Every active item: price list margin (base-unit ItemPrices row of the latest batch), stock in hand
            // (WarehouseStocks; ItemBatches.Stock is always 0), and what it really sold for in [@from, @to] (after discounts).
            // GP % = profit / selling price; markup % = profit / purchase price.
            ["margins"] = (Range, $"""
                {RU}
                ;WITH {S},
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
                ORDER BY CASE WHEN pr.PurchasePrice > 0 AND pr.SalesPrice > 0 THEN 0 ELSE 1 END, (pr.SalesPrice - pr.PurchasePrice) / NULLIF(pr.SalesPrice, 0), im.ItemName
                """),

            // Customers (Persons, PersonType 1; type 2 = suppliers) with phone and their bills (SalesHeader.LedgerID = Persons.LedgerID).
            // The shared "General Customer" walk-in account is left out.
            ["customers"] = (_ => new Args(), $"""
                {RU}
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
                ORDER BY CASE WHEN b.last_visit IS NULL THEN 1 ELSE 0 END, b.last_visit DESC, p.CreatedDate DESC
                """),

            // Stock ageing per item (FIFO): the stock in hand is taken from the newest stock-in rows (StockMovement
            // TransactionType 1 purchase, 3 sales return; BaseQuantity), so each piece gets the age of the purchase it came from.
            // Stock with no stock-in row (opening stock) is aged from the item's creation date. "As on" = today on the Qbizo server.
            ["ageing"] = (_ => new Args(), $"""
                {RU}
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
                ORDER BY a.avg_age DESC, stock_cost DESC
                """),

            // Purchase forecast: average daily sales over the last @days (from the first sale if the shop has sold for less
            // time), current stock, days it lasts, run-out date, last purchase and supplier (StockMovement: VoucherType 1 sale,
            // 3 sales return, 2 purchase; BaseQuantity; IsDeleted is NULL there). Suggested quantity is worked out on the page.
            ["forecast"] = (p => new Args { days = Clamp(Num(p, "days"), 7, 180, 30) }, $"""
                {RU}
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
                ORDER BY CASE WHEN sw.sold > 0 THEN 0 ELSE 1 END, CASE WHEN ISNULL(st.stock, 0) <= 0 THEN 0 ELSE st.stock * @effDays / NULLIF(sw.sold, 0) END, sw.sold DESC, im.ItemName
                """),

            // Bills of one day (drill-down).
            ["bills"] = (p => { var d = DateParam(p, "day", "day"); return new Args { from = d, to = d }; }, $"""
                {RU}
                ;WITH {S}
                SELECT s.TransactionID AS id, s.VoucherNumber AS bill_no, CONVERT(CHAR(5), s.TransactionDate, 108) AS time,
                       (SELECT SUM(x.Quantity) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS qty, s.TotalDiscount AS discount, s.TotalTax AS tax, s.GrandTotal AS total,
                       (SELECT SUM(x.Profit) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS profit,
                       (SELECT COUNT(*) FROM dbo.SalesDetails x WHERE x.TransactionID = s.TransactionID) AS lines,
                       STUFF((SELECT DISTINCT ', ' + ISNULL(pm.Name, 'Other') FROM dbo.PaymentDetails pd LEFT JOIN dbo.PaymentMethods pm ON pm.PaymentMethodID = pd.PaymentMethodID
                              WHERE pd.InvoiceTransactionID = s.TransactionID FOR XML PATH('')), 1, 2, '') AS paid_by,
                       NULLIF(LTRIM(RTRIM(ISNULL(s.PartyName, ''))), '') AS customer, NULLIF(LTRIM(RTRIM(ISNULL(s.PartyMobile, ''))), '') AS mobile
                FROM s ORDER BY s.TransactionDate
                """),

            // Lines of one bill.
            ["billItems"] = (p => new Args { id = Math.Max(1, Math.Min(int.MaxValue, Num(p, "id") ?? 0)) }, $"""
                {RU}
                SELECT x.SlNo AS sl, ISNULL(im.ItemName, x.ItemDescription) AS item, im.ItemCode AS code, x.Quantity AS qty, x.UnitPrice AS price,
                       x.Discount AS discount, x.NetTotal AS total, x.Profit AS profit, pg.GroupName AS item_group
                FROM dbo.SalesDetails x
                JOIN dbo.SalesHeader h ON h.TransactionID = x.TransactionID AND h.IsActive = 1 AND h.IsDeleted = 0
                LEFT JOIN dbo.ItemMaster im ON im.ItemID = x.ItemCode
                LEFT JOIN dbo.ProductGroup pg ON pg.GrouptID = im.ProductGrouptID
                WHERE x.TransactionID = @id ORDER BY x.SlNo, x.TransactionDetailID
                """),
        };

        public async Task<QbizoResult> runReport(QbizoReportRequest request, CancellationToken ct)
        {
            if (connStr == null) return new QbizoResult { ok = false, code = "NOT_CONFIGURED", message = "The server has no Qbizo connection set up" };
            var name = request?.name ?? "";
            if (!Reports.TryGetValue(name, out var def)) return new QbizoResult { ok = false, code = "BAD_REPORT", message = "Unknown report" };

            Args args;
            try { args = def.args(request!.@params ?? new()); }
            catch (BadParams e) { return new QbizoResult { ok = false, code = "BAD_PARAMS", message = e.Message }; }

            var key = $"qbizo|{name}|{args.from:yyyy-MM-dd}|{args.to:yyyy-MM-dd}|{args.limit}|{args.id}|{args.days}";
            if (cache.TryGetValue(key, out QbizoResult? hit) && hit != null) return hit;

            try
            {
                await using var cn = new SqlConnection(connStr);
                await cn.OpenAsync(ct);
                await using var cmd = new SqlCommand(def.sql, cn) { CommandTimeout = 45 };
                if (args.from != null) cmd.Parameters.Add("@from", SqlDbType.Date).Value = args.from.Value;
                if (args.to != null) cmd.Parameters.Add("@to", SqlDbType.Date).Value = args.to.Value;
                if (args.limit != null) cmd.Parameters.Add("@limit", SqlDbType.Int).Value = args.limit.Value;
                if (args.id != null) cmd.Parameters.Add("@id", SqlDbType.BigInt).Value = args.id.Value;
                if (args.days != null) cmd.Parameters.Add("@days", SqlDbType.Int).Value = args.days.Value;

                var sets = new List<List<Dictionary<string, object?>>>();
                await using var rd = await cmd.ExecuteReaderAsync(ct);
                do
                {
                    var rows = new List<Dictionary<string, object?>>();
                    while (await rd.ReadAsync(ct))
                    {
                        var row = new Dictionary<string, object?>(rd.FieldCount);
                        for (int i = 0; i < rd.FieldCount; i++) row[rd.GetName(i)] = rd.IsDBNull(i) ? null : rd.GetValue(i);
                        rows.Add(row);
                    }
                    sets.Add(rows);
                } while (await rd.NextResultAsync(ct));

                var result = new QbizoResult { ok = true, sets = sets };
                cache.Set(key, result, CacheFor);
                return result;
            }
            catch (SqlException e) when (e.Number is -2 or 53 or 2 or 10060 or 10061 or 11001 or 258 or 121 or 64 or 10054)
            {
                return new QbizoResult { ok = false, code = "OFFLINE", message = "Cannot reach the Qbizo server in the shop (check the shop PC and the WireGuard tunnel)." };
            }
            catch (SqlException e)
            {
                return new QbizoResult { ok = false, code = "ERROR", message = "Qbizo: " + e.Message };
            }
        }
    }
}
