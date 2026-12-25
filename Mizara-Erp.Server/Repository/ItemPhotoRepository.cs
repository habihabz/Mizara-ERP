using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Data.Common;

namespace Mizara_Erp.Server.Repository
{
    public class ItemPhotoRepository : IItemPhoto
    {
        private const int MaxPhotos = 12;
        private readonly DBContext db;
        private readonly IWebsite iweb;
        private readonly IShopQbizo ishopq;
        private readonly ILogger<ItemPhotoRepository> logger;
        private readonly IHttpClientFactory http;

        public ItemPhotoRepository(DBContext _db, IWebsite _iweb, IShopQbizo _ishopq, ILogger<ItemPhotoRepository> _logger, IHttpClientFactory _http)
        {
            http = _http;
            db = _db;
            iweb = _iweb;
            ishopq = _ishopq;
            logger = _logger;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private DbResult exec(string sql, params SqlParameter[] parms) =>
            db.Set<DbResult>().FromSqlRaw(sql, parms).ToList().FirstOrDefault() ?? new DbResult();

        private int userId(string username) =>
            db.Users.Where(u => u.u_username == username).Select(u => u.u_id).FirstOrDefault();

        /// <summary>Runs a read SP and returns every result set (column -> value, DBNull -> null).</summary>
        private List<List<Dictionary<string, object?>>> sets(string sp, params SqlParameter[] parms)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "dbo." + sp;
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.Parameters.AddRange(parms);
                using DbDataReader reader = cmd.ExecuteReader();
                var all = new List<List<Dictionary<string, object?>>>();
                do
                {
                    var list = new List<Dictionary<string, object?>>();
                    while (reader.Read())
                    {
                        var row = new Dictionary<string, object?>(reader.FieldCount);
                        for (var i = 0; i < reader.FieldCount; i++)
                            row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
                        list.Add(row);
                    }
                    all.Add(list);
                } while (reader.NextResult());
                return all;
            }
            finally
            {
                if (opened) conn.Close();
            }
        }

        public List<Dictionary<string, object?>> counts() => sets("getItemPhotoCounts").FirstOrDefault() ?? new();

        public ItemPhotoSet photos(long item)
        {
            var s = sets("getItemPhotos", p("item", SqlDbType.BigInt, item));
            return new ItemPhotoSet { photos = s.ElementAtOrDefault(0) ?? new(), shop = s.ElementAtOrDefault(1) ?? new() };
        }

        public async Task<List<ItemPhotoUploadResult>> upload(ItemPhotoUpload input, List<IFormFile> files, string username)
        {
            var results = new List<ItemPhotoUploadResult>();
            if (input.item <= 0) { results.Add(new ItemPhotoUploadResult { message = "Choose the product first" }); return results; }
            if (files == null || files.Count == 0) { results.Add(new ItemPhotoUploadResult { message = "Please choose a photo" }); return results; }
            var user = userId(username);
            foreach (var f in files.Take(MaxPhotos))
            {
                var res = new ItemPhotoUploadResult { file_name = f.FileName };
                results.Add(res);
                var saved = await iweb.saveWebImage(f);   // checks type (JPG / PNG / WEBP by content) and size (5 MB)
                if (saved.message != "Success") { res.message = saved.message; continue; }
                var r = exec("EXEC dbo.addItemPhoto @item, @code, @name, @barcode, @file, @user",
                    p("item", SqlDbType.BigInt, input.item), p("code", SqlDbType.NVarChar, input.code?.Trim()),
                    p("name", SqlDbType.NVarChar, input.name?.Trim()), p("barcode", SqlDbType.VarChar, input.barcode?.Trim()),
                    p("file", SqlDbType.VarChar, saved.file_name), p("user", SqlDbType.Int, user));
                res.id = r.id;
                res.message = r.message;
                res.file_name = saved.file_name;
                if (r.id <= 0) removeFile(saved.file_name);   // not recorded (e.g. 12 photos already): do not keep the file
            }
            // the photos go on the online shop product page: add the item to the shop when it is not there yet
            if (results.Any(x => x.id > 0))
            {
                try
                {
                    var shop = await ishopq.ensureOnShop(input.item, user, CancellationToken.None);
                    if (shop != null)
                        results[0].shop = shop.id > 0 ? (shop.online ? "Added to the online shop" : "Added to the shop catalog (hidden)")
                                                      : "Not added to the online shop: " + shop.message;
                }
                catch (Exception ex)
                {
                    logger.LogWarning(ex, "Adding Qbizo item {Item} to the shop failed", input.item);
                    results[0].shop = "Not added to the online shop (Qbizo not reachable)";
                }
            }
            return results;
        }

        public DbResult delete(int id)
        {
            var r = exec("EXEC dbo.deleteItemPhoto @id", p("id", SqlDbType.Int, id));
            if (r.id <= 0) return r;
            if (r.message != "KEEP") removeFile(r.message);
            return new DbResult { id = r.id, message = "Photo deleted" };
        }

        private const int MaxDownload = 8 * 1024 * 1024;

        public async Task<(byte[]? bytes, string type, string message)> fetchImage(string? url, CancellationToken ct)
        {
            if (!Uri.TryCreate(url?.Trim(), UriKind.Absolute, out var uri) || (uri.Scheme != Uri.UriSchemeHttps && uri.Scheme != Uri.UriSchemeHttp))
                return (null, "", "Paste the image address (it starts with https://)");
            using var client = http.CreateClient("item-photo-fetch");
            client.Timeout = TimeSpan.FromSeconds(20);
            client.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (compatible; MizaraERP/1.0; +https://mizarafancy.com)");
            client.DefaultRequestHeaders.Accept.ParseAdd("image/avif,image/webp,image/png,image/jpeg,image/*;q=0.8");
            // follow up to 4 redirects by hand so every hop is checked against private addresses
            for (var hop = 0; hop < 5; hop++)
            {
                if (!await isPublicHost(uri, ct)) return (null, "", "That address cannot be used");
                using var req = new HttpRequestMessage(HttpMethod.Get, uri);
                HttpResponseMessage resp;
                try { resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct); }
                catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
                { return (null, "", "Could not download the image from that site"); }
                using (resp)
                {
                    if ((int)resp.StatusCode is >= 300 and < 400 && resp.Headers.Location != null)
                    {
                        uri = resp.Headers.Location.IsAbsoluteUri ? resp.Headers.Location : new Uri(uri, resp.Headers.Location);
                        if (uri.Scheme != Uri.UriSchemeHttps && uri.Scheme != Uri.UriSchemeHttp) return (null, "", "That address cannot be used");
                        continue;
                    }
                    if (!resp.IsSuccessStatusCode) return (null, "", $"The site refused the download ({(int)resp.StatusCode})");
                    var type = resp.Content.Headers.ContentType?.MediaType ?? "";
                    if (resp.Content.Headers.ContentLength > MaxDownload) return (null, "", "The image is too large (over 8 MB)");
                    await using var s = await resp.Content.ReadAsStreamAsync(ct);
                    using var ms = new MemoryStream();
                    var buf = new byte[81920];
                    int n;
                    while ((n = await s.ReadAsync(buf, ct)) > 0)
                    {
                        ms.Write(buf, 0, n);
                        if (ms.Length > MaxDownload) return (null, "", "The image is too large (over 8 MB)");
                    }
                    var bytes = ms.ToArray();
                    var kind = imageKind(bytes);
                    if (kind == null)
                        return (null, "", type.Contains("html") ? "That is a web page, not an image. Right-click the photo → Copy image address." : "That address is not a JPG, PNG, WEBP or GIF image");
                    return (bytes, kind, "OK");
                }
            }
            return (null, "", "Too many redirects");
        }

        /// <summary>Image type from the first bytes (not from what the site claims).</summary>
        private static string? imageKind(byte[] b)
        {
            if (b.Length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return "image/jpeg";
            if (b.Length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return "image/png";
            if (b.Length > 12 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) return "image/webp";
            if (b.Length > 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return "image/gif";
            return null;
        }

        /// <summary>Only public internet addresses: no localhost, private, link-local, CGNAT or WireGuard / LAN ranges.</summary>
        private static async Task<bool> isPublicHost(Uri uri, CancellationToken ct)
        {
            if (!uri.IsDefaultPort && uri.Port != 80 && uri.Port != 443) return false;
            System.Net.IPAddress[] ips;
            try { ips = System.Net.IPAddress.TryParse(uri.DnsSafeHost, out var ip) ? new[] { ip } : await System.Net.Dns.GetHostAddressesAsync(uri.DnsSafeHost, ct); }
            catch { return false; }
            if (ips.Length == 0) return false;
            foreach (var a0 in ips)
            {
                var a = a0.IsIPv4MappedToIPv6 ? a0.MapToIPv4() : a0;
                if (System.Net.IPAddress.IsLoopback(a) || a.Equals(System.Net.IPAddress.Any) || a.Equals(System.Net.IPAddress.IPv6Any)) return false;
                if (a.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork)
                {
                    var x = a.GetAddressBytes();
                    if (x[0] == 10 || x[0] == 127 || x[0] == 0 || (x[0] == 172 && x[1] >= 16 && x[1] <= 31) || (x[0] == 192 && x[1] == 168)
                        || (x[0] == 169 && x[1] == 254) || (x[0] == 100 && x[1] >= 64 && x[1] <= 127) || x[0] >= 224) return false;
                }
                else if (a.IsIPv6LinkLocal || a.IsIPv6SiteLocal || a.IsIPv6UniqueLocal || a.IsIPv6Multicast) return false;
            }
            return true;
        }

        public DbResult deleteShopPhoto(int id)
        {
            var r = exec("EXEC dbo.deleteItemShopPhoto @id", p("id", SqlDbType.Int, id));
            if (r.id <= 0) return r;
            if (r.message != "KEEP") removeFile(r.message);
            return new DbResult { id = r.id, message = "Photo deleted" };
        }

        public DbResult setMain(int id) => exec("EXEC dbo.setItemPhotoMain @id", p("id", SqlDbType.Int, id));

        private void removeFile(string file)
        {
            try
            {
                var path = iweb.getWebImagePath(file);
                if (path != null) File.Delete(path);
            }
            catch { /* a file left behind does no harm */ }
        }
    }
}
