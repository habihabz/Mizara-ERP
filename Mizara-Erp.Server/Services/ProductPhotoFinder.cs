using System.Text.Json;

namespace Mizara_Erp.Server.Services
{
    /// <summary>A product photo found online: the image bytes, file extension and the credit line to show with it.</summary>
    public sealed record FoundPhoto(byte[] bytes, string ext, string credit, string source);

    /// <summary>
    /// Finds the real photo of a branded product by its EAN barcode in the open product databases
    /// (Open Beauty Facts, Open Food Facts, Open Products Facts — free, no key). Their photos are CC BY-SA:
    /// the returned credit must be shown next to the photo. Only images from those sites are downloaded.
    /// </summary>
    public class ProductPhotoFinder
    {
        private static readonly (string site, string name)[] Sources =
        {
            ("world.openbeautyfacts.org", "Open Beauty Facts"),
            ("world.openfoodfacts.org", "Open Food Facts"),
            ("world.openproductsfacts.org", "Open Products Facts"),
        };
        private static readonly string[] ImageHosts = { "images.openbeautyfacts.org", "images.openfoodfacts.org", "images.openproductsfacts.org", "static.openfoodfacts.org" };
        private const long MaxBytes = 5 * 1024 * 1024;

        private readonly IHttpClientFactory http;
        private readonly ILogger<ProductPhotoFinder> logger;

        public ProductPhotoFinder(IHttpClientFactory _http, ILogger<ProductPhotoFinder> _logger)
        {
            http = _http;
            logger = _logger;
        }

        public static bool IsBarcode(string? s) => !string.IsNullOrEmpty(s) && s.Length is >= 8 and <= 14 && s.All(char.IsAsciiDigit);

        public async Task<FoundPhoto?> FindAsync(string? barcode, CancellationToken ct)
        {
            if (!IsBarcode(barcode)) return null;
            var client = http.CreateClient();
            client.Timeout = TimeSpan.FromSeconds(15);
            client.DefaultRequestHeaders.UserAgent.ParseAdd("MizaraERP/1.0 (+https://mizarafancy.com)");

            foreach (var (site, name) in Sources)
            {
                try
                {
                    using var res = await client.GetAsync($"https://{site}/api/v2/product/{barcode}.json?fields=product_name,image_front_url,image_url", ct);
                    if (!res.IsSuccessStatusCode) continue;
                    using var doc = JsonDocument.Parse(await res.Content.ReadAsStringAsync(ct));
                    var root = doc.RootElement;
                    if (!root.TryGetProperty("status", out var st) || st.ValueKind != JsonValueKind.Number || st.GetInt32() != 1) continue;
                    if (!root.TryGetProperty("product", out var p)) continue;
                    var url = Str(p, "image_front_url") ?? Str(p, "image_url");
                    if (url == null) continue;
                    // ".400.jpg" is the small copy; ".full.jpg" is the original upload. Try the large one first.
                    var urls = url.Contains(".400.") ? new[] { url.Replace(".400.", ".full."), url } : new[] { url };
                    foreach (var u in urls)
                    {
                        var img = await Download(client, u, ct);
                        if (img != null)
                            return new FoundPhoto(img.Value.bytes, img.Value.ext, $"Photo: {name} (CC BY-SA)", $"https://{site}/product/{barcode}");
                    }
                }
                catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
                catch (Exception ex)
                {
                    logger.LogInformation("Photo lookup {Site} {Barcode} failed: {Message}", site, barcode, ex.Message);
                }
            }
            return null;
        }

        private static string? Str(JsonElement e, string k) =>
            e.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(v.GetString()) ? v.GetString() : null;

        private static async Task<(byte[] bytes, string ext)?> Download(HttpClient client, string url, CancellationToken ct)
        {
            if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps || !ImageHosts.Contains(uri.Host)) return null;
            using var res = await client.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead, ct);
            if (!res.IsSuccessStatusCode) return null;
            if (res.Content.Headers.ContentLength > MaxBytes) return null;
            await using var s = await res.Content.ReadAsStreamAsync(ct);
            using var ms = new MemoryStream();
            var buf = new byte[81920];
            int n;
            while ((n = await s.ReadAsync(buf, ct)) > 0)
            {
                ms.Write(buf, 0, n);
                if (ms.Length > MaxBytes) return null;
            }
            var b = ms.ToArray();
            if (b.Length < 2000) return null;   // placeholder / broken image
            if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return (b, ".jpg");
            if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return (b, ".png");
            if (b.Length > 12 && b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' && b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P') return (b, ".webp");
            return null;
        }
    }
}
