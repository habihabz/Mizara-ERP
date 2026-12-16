using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// Anonymous read API for the online shop (shop.mizarafancy.com proxies /api/Store/ here).
    /// Exempt from the origin / mobile-key gate in Program.cs: return only what vw_ShopProducts publishes —
    /// never costs, exact stock or anything private. Reads are GET so browsers and Nginx can cache them.
    /// </summary>
    [Route("api/[controller]")]
    [ApiController]
    [AllowAnonymous]
    [EnableRateLimiting("store")]
    public class StoreController : ControllerBase
    {
        private readonly IStore istore;
        private readonly IConfiguration config;
        private readonly ILogger<StoreController> logger;

        public StoreController(IStore _istore, IConfiguration _config, ILogger<StoreController> _logger)
        {
            istore = _istore;
            config = _config;
            logger = _logger;
        }

        private void cache(int seconds) => Response.Headers.CacheControl = $"public, max-age={seconds}";

        private static List<Dictionary<string, object?>> set(List<List<Dictionary<string, object?>>> s, int i) =>
            i < s.Count ? s[i] : new();

        [HttpGet("getCategories")]
        public IActionResult getCategories()
        {
            cache(120);
            return Ok(istore.getCategories());
        }

        [HttpGet("getBrands")]
        public IActionResult getBrands()
        {
            cache(120);
            return Ok(istore.getBrands());
        }

        /// <summary>Listing: ?category=&amp;q=&amp;brands=a,b&amp;values=1,2&amp;min=&amp;max=&amp;stock=1&amp;flag=&amp;sort=&amp;page=&amp;size=</summary>
        [HttpGet("getProducts")]
        public IActionResult getProducts([FromQuery] StoreQuery q)
        {
            var s = istore.getProducts(q);
            cache(60);
            return Ok(new
            {
                meta = set(s, 0).FirstOrDefault(),
                items = set(s, 1),
                breadcrumb = set(s, 2),
                categories = set(s, 3),
                brands = set(s, 4),
                facets = set(s, 5),
            });
        }

        [HttpGet("getProduct")]
        public IActionResult getProduct([FromQuery] string? slug)
        {
            if (string.IsNullOrWhiteSpace(slug) || slug.Length > 150) return NotFound();
            var s = istore.getProduct(slug);
            var product = set(s, 0).FirstOrDefault();
            if (product == null) return NotFound();
            cache(60);
            return Ok(new
            {
                product,
                variants = set(s, 1),
                options = set(s, 2),
                images = set(s, 3),
                specs = set(s, 4),
                breadcrumb = set(s, 5),
                related = set(s, 6),
            });
        }

        [HttpGet("suggest")]
        public IActionResult suggest([FromQuery] string? q)
        {
            if (string.IsNullOrWhiteSpace(q) || q.Trim().Length < 2) return Ok(new { products = Array.Empty<object>(), categories = Array.Empty<object>(), brands = Array.Empty<object>() });
            var s = istore.suggest(q);
            cache(60);
            return Ok(new { products = set(s, 0), categories = set(s, 1), brands = set(s, 2) });
        }

        public class CartRequest { public List<int> variants { get; set; } = new(); }

        /// <summary>Current price and availability of the cart lines (the cart itself lives in the browser).</summary>
        [HttpPost("getCart")]
        [RequestSizeLimit(8 * 1024)]
        public IActionResult getCart([FromBody] CartRequest r)
        {
            Response.Headers.CacheControl = "no-store";
            return Ok(istore.getCart(r?.variants ?? new()));
        }

        /// <summary>sitemap.xml (Nginx serves it at shop.mizarafancy.com/sitemap.xml).</summary>
        [HttpGet("sitemap")]
        public IActionResult sitemap()
        {
            var baseUrl = (config["Shop:BaseUrl"] ?? "https://shop.mizarafancy.com").TrimEnd('/');
            var sb = new System.Text.StringBuilder();
            sb.Append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n");
            sb.Append($"  <url><loc>{baseUrl}/</loc><changefreq>daily</changefreq><priority>1.0</priority></url>\n");
            foreach (var r in istore.getSitemap())
            {
                var slug = r["slug"]?.ToString();
                if (string.IsNullOrEmpty(slug)) continue;
                var kind = r["kind"]?.ToString() == "c" ? "c" : "p";
                var loc = System.Security.SecurityElement.Escape($"{baseUrl}/{kind}/{Uri.EscapeDataString(slug)}");
                var mod = r["changed"] is DateTime d ? d.ToString("yyyy-MM-dd") : "";
                sb.Append($"  <url><loc>{loc}</loc>{(mod != "" ? $"<lastmod>{mod}</lastmod>" : "")}<changefreq>weekly</changefreq><priority>{(kind == "c" ? "0.8" : "0.7")}</priority></url>\n");
            }
            sb.Append("</urlset>\n");
            cache(3600);
            return Content(sb.ToString(), "application/xml; charset=utf-8");
        }
    }
}
