using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.StaticFiles;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// Anonymous endpoints for the public shop website (mizarafancy.com proxies /api/Public/ here).
    /// Read-only content + the contact form. Exempt from the origin / mobile-key gate in Program.cs,
    /// so nothing private may ever be added here. Reads are GET so browsers and Nginx can cache them.
    /// </summary>
    [Route("api/[controller]")]
    [ApiController]
    [AllowAnonymous]
    public class PublicController : ControllerBase
    {
        private readonly IWebsite iweb;
        private readonly IStore istore;
        private readonly ILogger<PublicController> logger;

        public PublicController(IWebsite _iweb, IStore _istore, ILogger<PublicController> _logger)
        {
            iweb = _iweb;
            istore = _istore;
            logger = _logger;
        }

        private void cache(int seconds) => Response.Headers.CacheControl = $"public, max-age={seconds}";

        // Settings, slides, collections and featured products for every page
        [HttpGet("getSite")]
        public IActionResult getSite()
        {
            cache(60);
            return Ok(iweb.getSiteData());
        }

        // Products of one collection (by slug), or all active products
        [HttpGet("getProducts")]
        public IActionResult getProducts([FromQuery] string? collection)
        {
            cache(60);
            var slug = (collection ?? "").Trim().ToLowerInvariant();
            if (slug.Length > 100) return BadRequest();
            return Ok(iweb.getWebProducts(0, true, false, slug));
        }

        // Products showcased on the website home page, from the online shop catalog (same public card data as
        // /api/Store/getProducts: name, slug, price, MRP, photos, in stock Y/N — no cost, no exact stock).
        // featured = products ticked "Featured (home page)" in ERP Catalog > Products (the owner picks them);
        // new arrivals and offers fill the "Fresh picks" tabs.
        [HttpGet("getShowcase")]
        public IActionResult getShowcase()
        {
            cache(120);
            List<Dictionary<string, object?>> items(string? flag, int size, string? sort = null)
            {
                try { return istore.getProducts(new StoreQuery { flag = flag, sort = sort, size = size, stock = "1" }).ElementAtOrDefault(1) ?? new(); }
                catch (Exception ex) { logger.LogWarning(ex, "Showcase {Flag} failed", flag); return new(); }
            }
            var featured = items("featured", 12);
            if (featured.Count == 0) featured = items(null, 12, "new");   // nothing ticked yet: newest products
            return Ok(new
            {
                featured,
                new_arrivals = items("new", 8),
                offers = items("sale", 8),
            });
        }

        // sitemap.xml for search engines (Nginx serves it at mizarafancy.com/sitemap.xml)
        [HttpGet("sitemap")]
        public IActionResult sitemap()
        {
            var site = iweb.getSiteData();
            var baseUrl = (site.settings.GetValueOrDefault("site_url") ?? "").Trim().TrimEnd('/');
            if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var u) || (u.Scheme != "https" && u.Scheme != "http"))
                baseUrl = "https://mizarafancy.com";

            var today = DateTime.UtcNow.ToString("yyyy-MM-dd");
            var urls = new List<(string loc, string freq, string pri)>
            {
                ($"{baseUrl}/", "weekly", "1.0"),
                ($"{baseUrl}/about.html", "monthly", "0.7"),
                ($"{baseUrl}/contact.html", "monthly", "0.8"),
            };

            var sb = new System.Text.StringBuilder();
            sb.Append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n");
            foreach (var (loc, freq, pri) in urls)
                sb.Append($"  <url><loc>{System.Security.SecurityElement.Escape(loc)}</loc><lastmod>{today}</lastmod><changefreq>{freq}</changefreq><priority>{pri}</priority></url>\n");
            sb.Append("</urlset>\n");

            cache(3600);
            return Content(sb.ToString(), "application/xml; charset=utf-8");
        }

        [HttpGet("image/{name}")]
        public IActionResult getImage(string name)
        {
            var path = iweb.getWebImagePath(name);
            if (path == null) return NotFound();
            if (!new FileExtensionContentTypeProvider().TryGetContentType(path, out var contentType))
                return NotFound();
            Response.Headers.CacheControl = "public, max-age=2592000, immutable";   // names are unique (date + guid)
            Response.Headers["X-Content-Type-Options"] = "nosniff";
            return PhysicalFile(path, contentType);
        }

        // Contact form
        [HttpPost("sendEnquiry")]
        [EnableRateLimiting("enquiry")]
        [RequestSizeLimit(16 * 1024)]
        public IActionResult sendEnquiry([FromBody] WebEnquiryForm form)
        {
            // Bots fill the hidden "website" field: pretend success, store nothing.
            if (!string.IsNullOrEmpty(form.website))
                return Ok(new DbResult { id = 1, message = "Thank you! We will get back to you soon." });

            try
            {
                var ip = HttpContext.Connection.RemoteIpAddress?.ToString() ?? "";
                var result = iweb.createWebEnquiry(form, ip.Length > 45 ? ip[..45] : ip);
                return result.id > 0 ? Ok(result) : BadRequest(result);
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "sendEnquiry failed");
                return BadRequest(new DbResult { message = "Sorry, your message could not be sent. Please call or WhatsApp us." });
            }
        }
    }
}
