using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Mizara_Erp.Server.Repository
{
    public class ShopQbizoRepository : IShopQbizo
    {
        private readonly DBContext db;
        private readonly ICatalog icat;
        private readonly IQbizo qbizo;
        private readonly IWebsite iweb;

        public ShopQbizoRepository(DBContext _db, ICatalog _icat, IQbizo _qbizo, IWebsite _iweb)
        {
            db = _db;
            icat = _icat;
            qbizo = _qbizo;
            iweb = _iweb;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private DbResult exec(string sql, params SqlParameter[] parms) =>
            db.Set<DbResult>().FromSqlRaw(sql, parms).ToList().FirstOrDefault() ?? new DbResult();

        public async Task<List<ShopImportResult>> importFromQbizo(ShopImportRequest request, CancellationToken ct)
        {
            var results = new List<ShopImportResult>();
            foreach (var it in request.items.Take(100))
            {
                var name = CleanName(it.name);
                var res = new ShopImportResult { item_id = it.item_id, name = name };
                results.Add(res);
                if (it.item_id <= 0 || it.category <= 0) { res.message = "Choose a shop category"; continue; }
                if (!(it.sell_price > 0)) { res.message = "No selling price in Qbizo"; continue; }

                var prep = exec("EXEC dbo.prepareQbizoProduct @item, @brand, @user",
                    p("item", SqlDbType.BigInt, it.item_id), p("brand", SqlDbType.NVarChar, it.brand), p("user", SqlDbType.Int, request.user));
                if (prep.message != "OK") { res.message = prep.message; continue; }

                var ean = ProductPhotoFinder.IsBarcode(it.ean?.Trim()) ? it.ean!.Trim() : null;
                // photos taken in Product Photos (ItemPhotos) come first; only items without one are looked up online
                var own = db.Database.SqlQueryRaw<string>("EXEC dbo.getItemPhotoFiles @item", p("item", SqlDbType.BigInt, it.item_id)).AsEnumerable().ToList();
                StoredPhoto? photo = null;
                if (own.Count == 0 && ean != null)
                {
                    try { photo = await iweb.storeFoundPhoto(ean, ct); }
                    catch (OperationCanceledException) { throw; }
                    catch { photo = null; }   // photo sites down: add the product without a photo
                }

                var sku = string.IsNullOrWhiteSpace(it.code) ? "QB" + it.item_id : it.code.Trim();
                var price = it.sell_price!.Value;
                var hsn = it.hsn?.Trim();
                var json = JsonSerializer.Serialize(new
                {
                    pr_name = name,
                    pr_category = it.category,
                    pr_brand = prep.id,
                    pr_hsn = hsn != null && hsn.Length <= 10 && Regex.IsMatch(hsn, "^[0-9]+$") ? hsn : null,
                    pr_show_online_yn = own.Count > 0 || photo != null || !request.online_only_with_photo ? "Y" : "N",
                    pr_featured_yn = request.featured ? "Y" : "N",
                    pr_new_arrival_yn = request.new_arrival ? "Y" : "N",
                    pr_active_yn = "Y",
                    variants = new[] { new {
                        pv_sku = sku.Length > 40 ? sku[..40] : sku,
                        pv_barcode = ean,
                        pv_price = price,
                        pv_mrp = it.mrp > price ? it.mrp : null,
                        pv_cost = it.purchase_price > 0 ? it.purchase_price : null,
                        pv_is_default_yn = "Y",
                        pv_active_yn = "Y",
                        opening_stock = it.stock > 0 ? Math.Floor(it.stock.Value) : 0m,
                    } },
                    images = own.Count > 0 ? own.Select((f, i) => (object)new { pi_file = f, pi_alt = name, pi_sort = i }).ToArray()
                           : photo == null ? Array.Empty<object>() : new object[] { new { pi_file = photo.file, pi_alt = name, pi_sort = 0 } },
                });
                var r = icat.saveProduct(json, request.user);
                res.id = r.id;
                res.message = r.message;
                if (r.id <= 0) continue;
                exec("EXEC dbo.linkQbizoProduct @product, @item, @credit",
                    p("product", SqlDbType.Int, r.id), p("item", SqlDbType.BigInt, it.item_id), p("credit", SqlDbType.NVarChar, photo?.credit));
                res.photo = own.Count > 0 ? $"{own.Count} own photo{(own.Count == 1 ? "" : "s")}" : photo?.source;
                res.online = own.Count > 0 || photo != null || !request.online_only_with_photo;
            }
            return results;
        }

        public List<long> linkedItems() => db.Database.SqlQueryRaw<long>("EXEC dbo.getQbizoLinkedItems").AsEnumerable().ToList();

        public async Task<DbResult> syncFromQbizo(CancellationToken ct)
        {
            var linked = linkedItems().ToHashSet();
            if (linked.Count == 0) return new DbResult { id = 0, message = "No shop product is linked to a Qbizo item" };

            var res = await qbizo.runReport(new QbizoReportRequest { name = "shopStock", @params = new() }, ct);
            if (!res.ok) return new DbResult { id = 0, message = res.message ?? "Qbizo is not reachable" };
            static decimal? dec(Dictionary<string, object?> r, string k) => r.TryGetValue(k, out var v) && v != null ? Convert.ToDecimal(v, CultureInfo.InvariantCulture) : null;
            var rows = (res.sets?.FirstOrDefault() ?? new())
                .Where(r => r.TryGetValue("item_id", out var v) && v != null && linked.Contains(Convert.ToInt64(v, CultureInfo.InvariantCulture)))
                .Select(r => new { item = Convert.ToInt64(r["item_id"], CultureInfo.InvariantCulture), price = dec(r, "sell_price"), mrp = dec(r, "mrp"), stock = dec(r, "stock") ?? 0 })
                .ToList();
            if (rows.Count == 0) return new DbResult { id = 0, message = "Linked items not found in Qbizo" };   // items deleted there: leave the products as they are
            var r = exec("EXEC dbo.shopSyncFromQbizo @json, @user", p("json", SqlDbType.NVarChar, JsonSerializer.Serialize(rows)), p("user", SqlDbType.Int, null));
            return new DbResult { id = rows.Count, message = $"{rows.Count} products updated from Qbizo, stock changed on {r.id}" };
        }

        public async Task<DbResult> findProductPhoto(int product, CancellationToken ct)
        {
            var d = icat.getProduct(product);
            if (d == null) return new DbResult { id = 0, message = "Product not found" };
            var barcode = d.variants.Select(v => v.TryGetValue("pv_barcode", out var b) ? b?.ToString()?.Trim() : null)
                                    .FirstOrDefault(ProductPhotoFinder.IsBarcode);
            if (barcode == null) return new DbResult { id = 0, message = "This product has no barcode. Add the barcode (EAN) on its variant first." };
            var photo = await iweb.storeFoundPhoto(barcode, ct);
            if (photo == null) return new DbResult { id = 0, message = "No photo found online for barcode " + barcode + ". Please upload your own photo." };
            var r = exec("EXEC dbo.addFoundProductPhoto @product, @file, @credit",
                p("product", SqlDbType.Int, product), p("file", SqlDbType.VarChar, photo.file), p("credit", SqlDbType.NVarChar, photo.credit));
            return r.id > 0 ? new DbResult { id = product, message = "Photo added from " + photo.source } : r;
        }

        public async Task<ShopImportResult?> ensureOnShop(long item, int user, CancellationToken ct)
        {
            if (item <= 0 || linkedItems().Contains(item)) return null;
            var res = await qbizo.runReport(new QbizoReportRequest { name = "webCatalog", @params = new() }, ct);
            if (!res.ok) return new ShopImportResult { item_id = item, message = res.message ?? "Qbizo is not reachable" };
            var row = (res.sets?.FirstOrDefault() ?? new()).FirstOrDefault(r => r.TryGetValue("item_id", out var v) && v != null && Convert.ToInt64(v, CultureInfo.InvariantCulture) == item);
            if (row == null) return new ShopImportResult { item_id = item, message = "Item not found in Qbizo" };
            string? s(string k) => row.TryGetValue(k, out var v) && v != null ? Convert.ToString(v, CultureInfo.InvariantCulture) : null;
            decimal? d(string k) => row.TryGetValue(k, out var v) && v != null ? Convert.ToDecimal(v, CultureInfo.InvariantCulture) : null;
            var it = new ShopImportItem
            {
                item_id = item, code = s("code"), name = s("item"), brand = s("brand"), ean = s("ean"), hsn = s("hsn"),
                sell_price = d("sell_price"), mrp = d("mrp"), purchase_price = d("purchase_price"), stock = d("stock"),
                category = GuessCategory(s("category"), s("item_group"), s("item")),
            };
            var list = await importFromQbizo(new ShopImportRequest { items = new() { it }, online_only_with_photo = true, user = user }, ct);
            return list.FirstOrDefault();
        }

        /// <summary>Shop category for a Qbizo item from words in its Qbizo category / group / name (same rules as the web Add from Qbizo).</summary>
        private int GuessCategory(string? category, string? group, string? item)
        {
            string c = (category ?? "").ToUpperInvariant(), g = (group ?? "").ToUpperInvariant(), n = (item ?? "").ToUpperInvariant();
            var gn = g + " " + n; var all = c + " " + gn; var cg = c + " " + g;
            bool m(string text, string pattern) => Regex.IsMatch(text, pattern);
            var name = "Gifts & Accessories";
            if (m(c, "GOLD COVERING|BRIDAL")) name = m(gn, "BANGLE|BRACELET|KADA") ? "Bangles & Bracelets" : "Bridal Sets";
            else if (m(c, "JWELLERY|JEWELLERY|JEWELRY|PEARL"))
                name = m(gn, "EAR|JHUMKA|STUD") ? "Earrings" : m(gn, "RING") ? "Rings" : m(gn, "BANGLE|BRACELET|KADA") ? "Bangles & Bracelets"
                     : m(gn, "NECK|CHAIN|HARAM|MALA|PENDANT") ? "Necklace Sets" : "Jewellery";
            else if (m(all, "PERFUME|ATTAR|ATHAR|DEO|MIST|FRAGRANCE"))
                name = m(all, "ATTAR|ATHAR|ITTAR") ? "Attar" : m(all, "DEO|MIST|SPRAY") ? "Body Mist & Deo" : "Perfumes";
            else if (m(cg, "SKIN|HAIR CARE|HYGIENE|PERSONAL|BATH|CREAM|LOTION|MOISTUR|FACE WASH|SERUM|SOAP")) name = "Skin Care";
            else if (m(all, "COSMETIC|MAKEUP|MAKE UP|NAIL|EYE|LIP|KAJAL|FOUNDATION|COMPACT"))
                name = m(gn, "LIP") ? "Lips" : m(gn, "EYE|KAJAL|MASCARA|LINER") ? "Eyes" : m(gn, "FACE|FOUNDATION|COMPACT|PRIMER|CONCEALER|BLUSH|POWDER") ? "Face"
                     : m(gn, "CREAM|LOTION|MOISTUR|SERUM") ? "Skin Care" : "Cosmetics";
            else if (m(cg, "HAIR")) name = "Hair Accessories";
            else if (m(all, "BAG|WALLET|CLUTCH|PURSE")) name = "Bags & Clutches";
            else if (m(all, "GIFT")) name = "Gift Sets";
            var cats = icat.getCategories(true);
            int? find(string x) => cats.Where(k => string.Equals(Convert.ToString(k.GetValueOrDefault("cat_name")), x, StringComparison.OrdinalIgnoreCase))
                                       .Select(k => (int?)Convert.ToInt32(k["cat_id"], CultureInfo.InvariantCulture)).FirstOrDefault();
            return find(name) ?? find("Gifts & Accessories")
                ?? cats.Select(k => (int?)Convert.ToInt32(k["cat_id"], CultureInfo.InvariantCulture)).FirstOrDefault() ?? 0;
        }

        /// <summary>"DAIRY MILK MRP 20" → "Dairy Milk": drop MRP tags, tidy spaces, title case.</summary>
        private static string CleanName(string? s)
        {
            var t = Regex.Replace(s ?? "", @"\bMRP\s*\.?\s*\d+(\.\d+)?\b", "", RegexOptions.IgnoreCase);
            t = Regex.Replace(t, @"\s+", " ").Trim();
            if (t.Length == 0) t = (s ?? "Product").Trim();
            t = CultureInfo.GetCultureInfo("en-IN").TextInfo.ToTitleCase(t.ToLowerInvariant());
            return t.Length > 150 ? t[..150] : t;
        }
    }
}
