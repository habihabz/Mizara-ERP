using Mizara_Erp.Server.Middleware;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>Product photos of Qbizo items (web Offline ERP > Product Photos, staff app "Product Photos").
    /// Images are shown through /api/Public/image/&lt;file&gt;.</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class ItemPhotoController : ControllerBase
    {
        private readonly IItemPhoto iphoto;
        private readonly ILogger<ItemPhotoController> logger;

        public ItemPhotoController(IItemPhoto _iphoto, ILogger<ItemPhotoController> _logger)
        {
            iphoto = _iphoto;
            logger = _logger;
        }

        private IActionResult run(Func<object> f, string what)
        {
            try { return Ok(f()); }
            catch (Exception ex)
            {
                logger.LogError(ex, "ItemPhoto {What} failed", what);
                return BadRequest(new DbResult { id = 0, message = "Could not " + what });
            }
        }

        [HttpPost("getItemPhotoCounts")]
        [MobileMenu("item_photos")]
        public IActionResult getItemPhotoCounts() => run(() => iphoto.counts(), "load the photo list");

        // also shown on the Items & Stock item detail (mobile key "items")
        [HttpPost("getItemPhotos")]
        [MobileMenu("item_photos", "items")]
        public IActionResult getItemPhotos([FromBody] ItemPhotoRequest r) => run(() => iphoto.photos(r.item), "load the photos");

        /// <summary>Multipart: fields item, code, name, barcode + one or more "files" (JPG / PNG / WEBP, 5 MB each, up to 12).</summary>
        [HttpPost("uploadItemPhotos")]
        [MobileMenu("item_photos", "items")]
        [RequestSizeLimit(64 * 1024 * 1024)]
        [RequestFormLimits(MultipartBodyLengthLimit = 64 * 1024 * 1024)]
        public async Task<IActionResult> uploadItemPhotos([FromForm] ItemPhotoUpload input, [FromForm] List<IFormFile> files)
        {
            try
            {
                return Ok(await iphoto.upload(input, files, User.Identity?.Name ?? ""));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "ItemPhoto upload failed");
                return BadRequest(new DbResult { id = 0, message = "Could not save the photos" });
            }
        }

        /// <summary>Image bytes from a web address (brand product page), for the page to align and upload.</summary>
        [HttpPost("fetchImage")]
        [MobileMenu("item_photos", "items")]
        public async Task<IActionResult> fetchImage([FromBody] ItemPhotoUrlRequest r, CancellationToken ct)
        {
            try
            {
                var (bytes, type, message) = await iphoto.fetchImage(r?.url, ct);
                return bytes == null ? BadRequest(new DbResult { id = 0, message = message }) : File(bytes, type);
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "ItemPhoto fetchImage failed");
                return BadRequest(new DbResult { id = 0, message = "Could not download the image" });
            }
        }

        [HttpPost("deleteItemPhoto")]
        [MobileMenu("item_photos")]
        public IActionResult deleteItemPhoto([FromBody] ItemPhotoIdRequest r) => run(() => iphoto.delete(r.id), "delete the photo");

        [HttpPost("deleteItemShopPhoto")]
        [MobileMenu("item_photos")]
        public IActionResult deleteItemShopPhoto([FromBody] ItemPhotoIdRequest r) => run(() => iphoto.deleteShopPhoto(r.id), "delete the photo");

        [HttpPost("setItemPhotoMain")]
        [MobileMenu("item_photos")]
        public IActionResult setItemPhotoMain([FromBody] ItemPhotoIdRequest r) => run(() => iphoto.setMain(r.id), "set the main photo");
    }
}
