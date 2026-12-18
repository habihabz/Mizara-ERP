using Mizara_Erp.Server.Middleware;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.StaticFiles;
using System.Security.Cryptography;
using System.Text;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class ShopController : ControllerBase
    {
        private readonly ILogger<ShopController> logger;
        private readonly IShop ishop;
        private readonly IConfiguration config;

        public ShopController(ILogger<ShopController> _logger, IShop _ishop, IConfiguration _config)
        {
            logger = _logger;
            ishop = _ishop;
            config = _config;
        }

        private string username => User.Identity?.Name ?? "";

        [HttpPost("getShops")]
        [Authorize]
        public List<Shop> getShops() => ishop.getShops();

        [HttpPost("deleteShop")]
        [Authorize]
        public DbResult deleteShop([FromBody] int id) => ishop.deleteShop(id);

        [HttpPost("getShop")]
        [Authorize]
        public Shop getShop([FromBody] int id) => ishop.getShop(id);

        [HttpPost("createOrUpdateShop")]
        [Authorize]
        public DbResult createOrUpdateShop([FromBody] Shop shop) => ishop.createOrUpdateShop(shop);

        // ───────── Legal documents (admin or Option "ShopDocuments") ─────────

        /// <summary>{ allowed } — whether this user may see and manage shop documents.</summary>
        [HttpPost("canSeeDocuments")]
        [Authorize]
        public IActionResult canSeeDocuments() => Ok(new { allowed = ishop.canSeeDocuments(username) });

        [HttpPost("getShopDocuments")]
        [Authorize]
        [MobileMenu("shop_documents")]
        public IActionResult getShopDocuments([FromBody] ShopDocumentFilter filter)
        {
            if (!ishop.canSeeDocuments(username)) return StatusCode(403, new { message = "NO_SHOP_DOCUMENTS" });
            return Ok(ishop.getShopDocuments(filter?.shop ?? 0, username));
        }

        [HttpPost("createOrUpdateShopDocument")]
        [Authorize]
        public IActionResult createOrUpdateShopDocument([FromBody] ShopDocument doc) => Ok(ishop.createOrUpdateShopDocument(doc, username));

        [HttpPost("deleteShopDocument")]
        [Authorize]
        public IActionResult deleteShopDocument([FromBody] int id) => Ok(ishop.deleteShopDocument(id, username));

        [HttpPost("uploadShopDocument")]
        [Authorize]
        [RequestSizeLimit(11 * 1024 * 1024)]
        public async Task<IActionResult> uploadShopDocument(IFormFile file)
        {
            if (!ishop.canSeeDocuments(username)) return StatusCode(403, new ShopFileResult { message = "You do not have the Shop Documents permission" });
            try
            {
                var result = await ishop.saveDocumentFile(file);
                return result.message == "Success" ? Ok(result) : BadRequest(result);
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "uploadShopDocument failed");
                return BadRequest(new ShopFileResult { message = ex.Message });
            }
        }

        /// <summary>The document file itself (the web client opens it as a blob).</summary>
        [HttpPost("getShopDocumentFile")]
        [Authorize]
        [MobileMenu("shop_documents")]
        public IActionResult getShopDocumentFile([FromBody] int id)
        {
            var f = ishop.getDocumentFile(id, username);
            if (f == null) return NotFound();
            return PhysicalFile(f.Value.path, contentType(f.Value.path));
        }

        /// <summary>
        /// A link valid for 5 minutes that opens the file without the login header (used by the staff app,
        /// which hands the file to the phone's browser / PDF viewer). The link is signed with the server key.
        /// </summary>
        [HttpPost("getShopDocumentLink")]
        [Authorize]
        [MobileMenu("shop_documents")]
        public IActionResult getShopDocumentLink([FromBody] int id)
        {
            if (ishop.getDocumentFile(id, username) == null) return NotFound(new { message = "File not found" });
            var exp = DateTimeOffset.UtcNow.AddMinutes(5).ToUnixTimeSeconds();
            var url = $"/files/shop-document/{id}?u={Uri.EscapeDataString(username)}&exp={exp}&sig={sign(id, username, exp)}";
            return Ok(new { url });
        }

        /// <summary>Opens a signed document link from getShopDocumentLink (outside /api, no login header needed).</summary>
        [HttpGet("/files/shop-document/{id:int}")]
        [AllowAnonymous]
        public IActionResult openSignedDocument(int id, [FromQuery] string u, [FromQuery] long exp, [FromQuery] string sig)
        {
            if (string.IsNullOrEmpty(u) || string.IsNullOrEmpty(sig) || exp < DateTimeOffset.UtcNow.ToUnixTimeSeconds())
                return StatusCode(403, "This link has expired — open the document again from the app.");
            if (!CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(sig), Encoding.ASCII.GetBytes(sign(id, u, exp))))
                return StatusCode(403, "Invalid link");
            var f = ishop.getDocumentFile(id, u);                 // permission is checked again for that user
            if (f == null) return NotFound("Document not found");
            Response.Headers["Cache-Control"] = "no-store";
            Response.Headers["X-Content-Type-Options"] = "nosniff";
            return PhysicalFile(f.Value.path, contentType(f.Value.path), enableRangeProcessing: true);   // shown in the browser, not downloaded
        }

        private static string contentType(string path) =>
            new FileExtensionContentTypeProvider().TryGetContentType(path, out var ct) ? ct : "application/octet-stream";

        private string sign(int id, string user, long exp)
        {
            var key = Encoding.UTF8.GetBytes((config["Jwt:Key"] ?? "") + "|shop-document");
            using var h = new HMACSHA256(key);
            return Convert.ToHexString(h.ComputeHash(Encoding.UTF8.GetBytes($"{id}|{user}|{exp}"))).ToLowerInvariant();
        }
    }
}
