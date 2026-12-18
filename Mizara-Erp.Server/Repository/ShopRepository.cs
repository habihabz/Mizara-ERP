using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class ShopRepository : IShop
    {
        private static readonly string[] AllowedExtensions = { ".pdf", ".jpg", ".jpeg", ".png", ".webp" };
        private const long MaxFileBytes = 10 * 1024 * 1024;

        private readonly DBContext db;
        private readonly IConfiguration config;
        private readonly IWebHostEnvironment env;

        public ShopRepository(DBContext _db, IConfiguration _config, IWebHostEnvironment _env)
        {
            db = _db;
            config = _config;
            env = _env;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private static string? s(string? v) => string.IsNullOrWhiteSpace(v) ? null : v.Trim();

        public DbResult createOrUpdateShop(Shop x)
        {
            var parms = new[]
            {
                p("s_id", SqlDbType.Int, x.s_id),
                p("s_name", SqlDbType.NVarChar, x.s_name ?? ""),
                p("s_active_yn", SqlDbType.Char, x.s_active_yn ?? "Y"),
                p("s_cre_by", SqlDbType.Int, x.s_cre_by ?? 0),
                p("s_code", SqlDbType.NVarChar, s(x.s_code)),
                p("s_legal_name", SqlDbType.NVarChar, s(x.s_legal_name)),
                p("s_owner_name", SqlDbType.NVarChar, s(x.s_owner_name)),
                p("s_address", SqlDbType.NVarChar, s(x.s_address)),
                p("s_city", SqlDbType.NVarChar, s(x.s_city)),
                p("s_state", SqlDbType.NVarChar, s(x.s_state)),
                p("s_pincode", SqlDbType.NVarChar, s(x.s_pincode)),
                p("s_country", SqlDbType.NVarChar, s(x.s_country)),
                p("s_phone", SqlDbType.NVarChar, s(x.s_phone)),
                p("s_email", SqlDbType.NVarChar, s(x.s_email)),
                p("s_gst_no", SqlDbType.NVarChar, s(x.s_gst_no)),
                p("s_pan_no", SqlDbType.NVarChar, s(x.s_pan_no)),
                p("s_licence_no", SqlDbType.NVarChar, s(x.s_licence_no)),
                p("s_licence_expiry", SqlDbType.Date, x.s_licence_expiry?.Date),
                p("s_shop_est_no", SqlDbType.NVarChar, s(x.s_shop_est_no)),
                p("s_shop_est_expiry", SqlDbType.Date, x.s_shop_est_expiry?.Date),
                p("s_country_code", SqlDbType.NVarChar, s(x.s_country_code)),
                p("s_nationality", SqlDbType.NVarChar, s(x.s_nationality)),
                p("s_currency", SqlDbType.VarChar, s(x.s_currency)),
                p("s_bank_account", SqlDbType.Int, x.s_bank_account > 0 ? x.s_bank_account : null),
                p("s_bill_footer", SqlDbType.NVarChar, s(x.s_bill_footer)),
            };
            return db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateShop @s_id,@s_name,@s_active_yn,@s_cre_by,@s_code,@s_legal_name,@s_owner_name,@s_address,@s_city,@s_state," +
                "@s_pincode,@s_country,@s_phone,@s_email,@s_gst_no,@s_pan_no,@s_licence_no,@s_licence_expiry,@s_shop_est_no,@s_shop_est_expiry," +
                "@s_country_code,@s_nationality,@s_currency,@s_bank_account,@s_bill_footer,'Y'", parms)
                .ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteShop(int id) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteShop @id", new SqlParameter("id", id)).ToList().FirstOrDefault() ?? new DbResult();

        public Shop getShop(int id) =>
            db.Set<Shop>().FromSqlRaw("EXEC dbo.getShop @id", new SqlParameter("id", id)).ToList().FirstOrDefault() ?? new Shop();

        public List<Shop> getShops() => db.Set<Shop>().FromSqlRaw("EXEC dbo.getShops").ToList();

        // ───────── Legal documents ─────────
        public bool canSeeDocuments(string username)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "SELECT dbo.fn_canSeeShopDocuments(@u)";
                cmd.Parameters.Add(p("u", SqlDbType.NVarChar, username));
                return (cmd.ExecuteScalar()?.ToString() ?? "N") == "Y";
            }
            finally { if (opened) conn.Close(); }
        }

        public List<ShopDocument> getShopDocuments(int shop, string username) =>
            db.Set<ShopDocument>().FromSqlRaw("EXEC dbo.getShopDocuments @shop, @username",
                p("shop", SqlDbType.Int, shop), p("username", SqlDbType.NVarChar, username)).ToList();

        public DbResult createOrUpdateShopDocument(ShopDocument d, string username)
        {
            var parms = new[]
            {
                p("sd_id", SqlDbType.Int, d.sd_id),
                p("sd_shop", SqlDbType.Int, d.sd_shop),
                p("sd_type", SqlDbType.NVarChar, d.sd_type ?? ""),
                p("sd_number", SqlDbType.NVarChar, s(d.sd_number)),
                p("sd_issue_date", SqlDbType.Date, d.sd_issue_date?.Date),
                p("sd_expiry_date", SqlDbType.Date, d.sd_expiry_date?.Date),
                p("sd_file_path", SqlDbType.NVarChar, s(d.sd_file_path) is string f ? Path.GetFileName(f) : null),
                p("sd_file_name", SqlDbType.NVarChar, s(d.sd_file_name)),
                p("sd_remarks", SqlDbType.NVarChar, s(d.sd_remarks)),
                p("username", SqlDbType.NVarChar, username),
            };
            return db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateShopDocument @sd_id,@sd_shop,@sd_type,@sd_number,@sd_issue_date,@sd_expiry_date,@sd_file_path,@sd_file_name,@sd_remarks,@username",
                parms).ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteShopDocument(int id, string username) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteShopDocument @id, @username",
                p("id", SqlDbType.Int, id), p("username", SqlDbType.NVarChar, username)).ToList().FirstOrDefault() ?? new DbResult();

        private string documentFolder()
        {
            var configured = config["ConnectionStrings:FileLocation"];
            var drive = string.IsNullOrWhiteSpace(configured) ? null : Path.GetPathRoot(Path.GetFullPath(configured));
            var fallback = Path.Combine(env.ContentRootPath, "App_Data", "Attachments", "shop-documents");
            if (drive == null || !Directory.Exists(drive)) { Directory.CreateDirectory(fallback); return fallback; }
            var folder = Path.Combine(configured!, "shop-documents");
            try { Directory.CreateDirectory(folder); return folder; }
            catch (Exception ex) when (ex is UnauthorizedAccessException || ex is IOException)
            {
                Directory.CreateDirectory(fallback);   // the configured drive is not writable
                return fallback;
            }
        }

        public async Task<ShopFileResult> saveDocumentFile(IFormFile file)
        {
            if (file == null || file.Length == 0) return new ShopFileResult { message = "Please choose a file" };
            if (file.Length > MaxFileBytes) return new ShopFileResult { message = "File is too large (max 10 MB)" };
            var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (!AllowedExtensions.Contains(ext)) return new ShopFileResult { message = "Only PDF or image files (JPG, PNG, WEBP) are allowed" };
            var stored = $"{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}{ext}";
            await using (var fs = new FileStream(Path.Combine(documentFolder(), stored), FileMode.CreateNew))
                await file.CopyToAsync(fs);
            return new ShopFileResult { file_path = stored, file_name = Path.GetFileName(file.FileName), message = "Success" };
        }

        public (string path, string name)? getDocumentFile(int id, string username)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "dbo.getShopDocumentFile";
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.Parameters.Add(p("id", SqlDbType.Int, id));
                cmd.Parameters.Add(p("username", SqlDbType.NVarChar, username));
                using var r = cmd.ExecuteReader();
                if (!r.Read() || r["sd_file_path"] == DBNull.Value) return null;
                var name = Path.GetFileName(r["sd_file_path"].ToString()!);      // no folders / traversal
                if (!AllowedExtensions.Contains(Path.GetExtension(name).ToLowerInvariant())) return null;
                var full = Path.Combine(documentFolder(), name);
                if (!File.Exists(full)) return null;
                var original = r["sd_file_name"] == DBNull.Value ? name : r["sd_file_name"].ToString()!;
                return (full, original);
            }
            finally { if (opened) conn.Close(); }
        }
    }
}
