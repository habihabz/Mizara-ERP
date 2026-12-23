using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Text.Json;

namespace Mizara_Erp.Server.Repository
{
    public class WebsiteRepository : IWebsite
    {
        private static readonly string[] ImageExtensions = { ".jpg", ".jpeg", ".png", ".webp" };
        private const long MaxImageBytes = 5 * 1024 * 1024;

        private readonly DBContext db;
        private readonly IConfiguration config;
        private readonly IWebHostEnvironment env;
        private readonly IQbizo qbizo;
        private readonly ProductPhotoFinder photos;

        public WebsiteRepository(DBContext _db, IConfiguration _config, IWebHostEnvironment _env, IQbizo _qbizo, ProductPhotoFinder _photos)
        {
            db = _db;
            config = _config;
            env = _env;
            qbizo = _qbizo;
            photos = _photos;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private DbResult write(string sp, string json, int user) =>
            db.Set<DbResult>().FromSqlRaw($"EXEC dbo.{sp} @json, @user",
                param("json", SqlDbType.NVarChar, json), param("user", SqlDbType.Int, user))
              .ToList().FirstOrDefault() ?? new DbResult();

        private DbResult byId(string sp, int id) =>
            db.Set<DbResult>().FromSqlRaw($"EXEC dbo.{sp} @id", param("id", SqlDbType.Int, id))
              .ToList().FirstOrDefault() ?? new DbResult();

        private static string yn(bool b) => b ? "Y" : "N";

        // ─── Settings ─────────────────────────────────────────
        public List<WebSetting> getWebSettings() =>
            db.Set<WebSetting>().FromSqlRaw("EXEC dbo.getWebSettings").ToList();

        public DbResult saveWebSettings(WebSettingsSaveRequest request)
        {
            var json = JsonSerializer.Serialize(request.settings.Select(s => new { s.ws_key, s.ws_value }));
            return write("saveWebSettings", json, request.user);
        }

        // ─── Slides ───────────────────────────────────────────
        public List<WebSlide> getWebSlides(bool activeOnly) =>
            db.Set<WebSlide>().FromSqlRaw("EXEC dbo.getWebSlides @active_only",
                param("active_only", SqlDbType.Char, yn(activeOnly))).ToList();

        public DbResult createOrUpdateWebSlide(WebSlide slide, int user) =>
            write("createOrUpdateWebSlide", JsonSerializer.Serialize(slide), user);

        public DbResult deleteWebSlide(int id) => byId("deleteWebSlide", id);

        // ─── Collections ──────────────────────────────────────
        public List<WebCollection> getWebCollections(bool activeOnly) =>
            db.Set<WebCollection>().FromSqlRaw("EXEC dbo.getWebCollections @active_only",
                param("active_only", SqlDbType.Char, yn(activeOnly))).ToList();

        public DbResult createOrUpdateWebCollection(WebCollection collection, int user) =>
            write("createOrUpdateWebCollection", JsonSerializer.Serialize(collection), user);

        public DbResult deleteWebCollection(int id) => byId("deleteWebCollection", id);

        // ─── Products ─────────────────────────────────────────
        public List<WebProduct> getWebProducts(int collection, bool activeOnly, bool featuredOnly = false, string collectionSlug = "") =>
            db.Set<WebProduct>().FromSqlRaw("EXEC dbo.getWebProducts @collection, @active_only, @featured, @collection_slug",
                param("collection", SqlDbType.Int, collection),
                param("active_only", SqlDbType.Char, yn(activeOnly)),
                param("featured", SqlDbType.Char, yn(featuredOnly)),
                param("collection_slug", SqlDbType.VarChar, collectionSlug ?? "")).ToList();

        public DbResult createOrUpdateWebProduct(WebProduct product, int user) =>
            write("createOrUpdateWebProduct", JsonSerializer.Serialize(product), user);

        public DbResult deleteWebProduct(int id) => byId("deleteWebProduct", id);

        public async Task<DbResult> syncWebProductsFromQbizo(CancellationToken ct)
        {
            var items = getWebProducts(0, false).Where(p => p.wp_qbizo_item > 0).Select(p => p.wp_qbizo_item!.Value).Distinct().ToList();
            if (items.Count == 0) return new DbResult { id = 0, message = "No product is linked to a Qbizo item" };

            static decimal? dec(Dictionary<string, object?> r, string k) => r.TryGetValue(k, out var v) && v != null ? Convert.ToDecimal(v) : null;
            var rows = new List<object>();
            foreach (var item in items)
            {
                var res = await qbizo.runReport(new QbizoReportRequest
                {
                    name = "itemDetail",
                    @params = new() { ["id"] = JsonSerializer.SerializeToElement(item) }
                }, ct);
                if (!res.ok) return new DbResult { id = 0, message = res.message ?? "Qbizo is not reachable" };
                var row = res.sets?.FirstOrDefault()?.FirstOrDefault();
                if (row == null) continue;   // item deleted in Qbizo: leave the product as it is
                rows.Add(new { item, price = dec(row, "sell_price"), mrp = dec(row, "mrp"), stock = dec(row, "stock") ?? 0 });
            }
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.setWebProductsFromQbizo @json",
                    param("json", SqlDbType.NVarChar, JsonSerializer.Serialize(rows)))
                .ToList().FirstOrDefault() ?? new DbResult();
        }

        public async Task<List<WebImportResult>> importWebProductsFromQbizo(WebImportRequest request, CancellationToken ct)
        {
            var results = new List<WebImportResult>();
            var sort = (getWebProducts(0, false).Select(p => (int?)p.wp_sort).Max() ?? 0) + 10;
            foreach (var it in request.items.Take(200))
            {
                var brand = string.IsNullOrWhiteSpace(it.brand) || it.brand.Trim().Equals("GENERAL", StringComparison.OrdinalIgnoreCase) ? null : it.brand.Trim();
                var ean = ProductPhotoFinder.IsBarcode(it.ean?.Trim()) ? it.ean!.Trim() : null;
                var price = it.sell_price > 0 ? it.sell_price : null;
                var product = new WebProduct
                {
                    wp_collection = it.collection,
                    wp_name = CleanName(it.name),
                    wp_price = price,
                    wp_old_price = price != null && it.mrp > price ? it.mrp : null,
                    wp_stock = it.stock == null ? null : (int)Math.Max(0, Math.Floor(it.stock.Value)),
                    wp_qbizo_item = it.item_id,
                    wp_brand = brand,
                    wp_barcode = ean,
                    wp_featured_yn = request.featured ? "Y" : "N",
                    wp_active_yn = "Y",
                    wp_sort = sort,
                };
                var r = createOrUpdateWebProduct(product, request.user);
                var res = new WebImportResult { item_id = it.item_id, name = product.wp_name, id = r.id, message = r.message };
                if (r.id > 0)
                {
                    sort += 10;
                    if (brand != null && ean != null) res.photo = await setFoundPhoto(r.id, ean, ct);
                }
                results.Add(res);
            }
            return results;
        }

        public async Task<DbResult> findWebProductPhoto(int id, CancellationToken ct)
        {
            var p = getWebProducts(0, false).FirstOrDefault(x => x.wp_id == id);
            if (p == null) return new DbResult { id = 0, message = "Product not found" };
            if (!ProductPhotoFinder.IsBarcode(p.wp_barcode)) return new DbResult { id = 0, message = "This product has no barcode (link it to a Qbizo item that has one)" };
            var source = await setFoundPhoto(id, p.wp_barcode!, ct);
            return source == null
                ? new DbResult { id = 0, message = "No photo found online for barcode " + p.wp_barcode + ". Please upload your own photo." }
                : new DbResult { id = id, message = "Photo added from " + source };
        }

        /// <summary>Finds the photo by barcode, stores it in the website image folder and sets it on the product. Returns the source name or null.</summary>
        private async Task<string?> setFoundPhoto(int id, string barcode, CancellationToken ct)
        {
            var found = await photos.FindAsync(barcode, ct);
            if (found == null) return null;
            var stored = $"{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}{found.ext}";
            await File.WriteAllBytesAsync(Path.Combine(imageFolder(), stored), found.bytes, ct);
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.setWebProductPhoto @id, @image, @credit",
                    param("id", SqlDbType.Int, id), param("image", SqlDbType.VarChar, stored), param("credit", SqlDbType.NVarChar, found.credit))
                .ToList();
            return found.credit.Replace("Photo: ", "").Replace(" (CC BY-SA)", "");
        }

        /// <summary>"DAIRY MILK MRP 20" → "Dairy Milk": drop MRP tags, tidy spaces, title case.</summary>
        private static string CleanName(string? s)
        {
            var t = System.Text.RegularExpressions.Regex.Replace(s ?? "", @"\bMRP\s*\.?\s*\d+(\.\d+)?\b", "", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
            t = System.Text.RegularExpressions.Regex.Replace(t, @"\s+", " ").Trim();
            if (t.Length == 0) t = (s ?? "Product").Trim();
            var ti = System.Globalization.CultureInfo.GetCultureInfo("en-IN").TextInfo;
            t = ti.ToTitleCase(t.ToLowerInvariant());
            return t.Length > 150 ? t[..150] : t;
        }

        // ─── Enquiries ────────────────────────────────────────
        public List<WebEnquiry> getWebEnquiries(WebEnquiryFilter filter) =>
            db.Set<WebEnquiry>().FromSqlRaw("EXEC dbo.getWebEnquiries @status, @from_date, @to_date",
                param("status", SqlDbType.VarChar, filter.status ?? ""),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date)).ToList();

        public DbResult createWebEnquiry(WebEnquiryForm form, string ip)
        {
            var json = JsonSerializer.Serialize(new
            {
                form.we_name, form.we_phone, form.we_email, form.we_subject, form.we_message, form.we_product
            });
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.createWebEnquiry @json, @ip",
                    param("json", SqlDbType.NVarChar, json), param("ip", SqlDbType.VarChar, ip))
                .ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult updateWebEnquiry(WebEnquiryUpdate r) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.updateWebEnquiry @id, @status, @notes, @user",
                    param("id", SqlDbType.Int, r.id),
                    param("status", SqlDbType.VarChar, r.status ?? "New"),
                    param("notes", SqlDbType.NVarChar, r.notes ?? ""),
                    param("user", SqlDbType.Int, r.user))
                .ToList().FirstOrDefault() ?? new DbResult();

        public DbResult deleteWebEnquiry(int id) => byId("deleteWebEnquiry", id);

        // ─── Public website bundle ────────────────────────────
        public WebSiteData getSiteData() => new WebSiteData
        {
            settings = getWebSettings().ToDictionary(s => s.ws_key, s => s.ws_value ?? ""),
            slides = getWebSlides(true),
            collections = getWebCollections(true),
            featured = getWebProducts(0, true, true),
        };

        // ─── Images ───────────────────────────────────────────
        // Folder: ConnectionStrings:FileLocation + "website" when that drive exists,
        // otherwise <content root>/App_Data/Attachments/website. Served by PublicController.getImage.
        private string imageFolder()
        {
            var configured = config["ConnectionStrings:FileLocation"];
            var drive = string.IsNullOrWhiteSpace(configured) ? null : Path.GetPathRoot(Path.GetFullPath(configured));
            var root = drive != null && Directory.Exists(drive)
                ? configured!
                : Path.Combine(env.ContentRootPath, "App_Data", "Attachments");
            var folder = Path.Combine(root, "website");
            Directory.CreateDirectory(folder);
            return folder;
        }

        // Real image check (not just the extension): JPEG FF D8 FF, PNG 89 50 4E 47, WEBP "RIFF....WEBP"
        private static bool looksLikeImage(byte[] h, string ext) => ext switch
        {
            ".jpg" or ".jpeg" => h.Length >= 3 && h[0] == 0xFF && h[1] == 0xD8 && h[2] == 0xFF,
            ".png" => h.Length >= 4 && h[0] == 0x89 && h[1] == 0x50 && h[2] == 0x4E && h[3] == 0x47,
            ".webp" => h.Length >= 12 && h[0] == 'R' && h[1] == 'I' && h[2] == 'F' && h[3] == 'F'
                                      && h[8] == 'W' && h[9] == 'E' && h[10] == 'B' && h[11] == 'P',
            _ => false
        };

        public async Task<WebImageResult> saveWebImage(IFormFile file)
        {
            if (file == null || file.Length == 0)
                return new WebImageResult { message = "Please choose an image" };
            if (file.Length > MaxImageBytes)
                return new WebImageResult { message = "Image is too large (max 5 MB)" };
            var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (!ImageExtensions.Contains(ext))
                return new WebImageResult { message = "Only JPG, PNG or WEBP images are allowed" };

            var head = new byte[12];
            await using (var s = file.OpenReadStream())
            {
                var read = await s.ReadAsync(head.AsMemory(0, 12));
                if (!looksLikeImage(head.Take(read).ToArray(), ext))
                    return new WebImageResult { message = "The file is not a valid image" };
            }

            var stored = $"{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}{(ext == ".jpeg" ? ".jpg" : ext)}";
            await using (var fs = new FileStream(Path.Combine(imageFolder(), stored), FileMode.CreateNew))
            {
                await file.CopyToAsync(fs);
            }
            return new WebImageResult { file_name = stored, message = "Success" };
        }

        public string? getWebImagePath(string fileName)
        {
            if (string.IsNullOrWhiteSpace(fileName)) return null;
            var name = Path.GetFileName(fileName);                       // no folders / traversal
            if (!ImageExtensions.Contains(Path.GetExtension(name).ToLowerInvariant())) return null;
            var full = Path.Combine(imageFolder(), name);
            return File.Exists(full) ? full : null;
        }
    }
}
