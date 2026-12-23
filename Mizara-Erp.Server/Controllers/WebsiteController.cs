using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>ERP admin screens for the shop website (pages website-content / website-products / website-enquiries).</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class WebsiteController : ControllerBase
    {
        private readonly IWebsite iweb;

        public WebsiteController(IWebsite _iweb)
        {
            iweb = _iweb;
        }

        // Settings
        [HttpPost("getWebSettings")]
        public IActionResult getWebSettings() => Ok(iweb.getWebSettings());

        [HttpPost("saveWebSettings")]
        public IActionResult saveWebSettings([FromBody] WebSettingsSaveRequest request) => Ok(iweb.saveWebSettings(request));

        // Slides
        [HttpPost("getWebSlides")]
        public IActionResult getWebSlides() => Ok(iweb.getWebSlides(false));

        [HttpPost("createOrUpdateWebSlide")]
        public IActionResult createOrUpdateWebSlide([FromBody] WebSaveRequest<WebSlide> request) =>
            request.item == null ? BadRequest() : Ok(iweb.createOrUpdateWebSlide(request.item, request.user));

        [HttpPost("deleteWebSlide")]
        public IActionResult deleteWebSlide([FromBody] WebIdRequest request) => Ok(iweb.deleteWebSlide(request.id));

        // Collections
        [HttpPost("getWebCollections")]
        public IActionResult getWebCollections() => Ok(iweb.getWebCollections(false));

        [HttpPost("createOrUpdateWebCollection")]
        public IActionResult createOrUpdateWebCollection([FromBody] WebSaveRequest<WebCollection> request) =>
            request.item == null ? BadRequest() : Ok(iweb.createOrUpdateWebCollection(request.item, request.user));

        [HttpPost("deleteWebCollection")]
        public IActionResult deleteWebCollection([FromBody] WebIdRequest request) => Ok(iweb.deleteWebCollection(request.id));

        // Products
        [HttpPost("getWebProducts")]
        public IActionResult getWebProducts([FromBody] WebProductFilter filter) =>
            Ok(iweb.getWebProducts(filter.collection, filter.active_only == "Y"));

        [HttpPost("createOrUpdateWebProduct")]
        public IActionResult createOrUpdateWebProduct([FromBody] WebSaveRequest<WebProduct> request) =>
            request.item == null ? BadRequest() : Ok(iweb.createOrUpdateWebProduct(request.item, request.user));

        [HttpPost("syncWebProductsFromQbizo")]
        public async Task<IActionResult> syncWebProductsFromQbizo(CancellationToken ct) => Ok(await iweb.syncWebProductsFromQbizo(ct));

        [HttpPost("importWebProductsFromQbizo")]
        public async Task<IActionResult> importWebProductsFromQbizo([FromBody] WebImportRequest request, CancellationToken ct) =>
            request?.items == null || request.items.Count == 0 ? BadRequest() : Ok(await iweb.importWebProductsFromQbizo(request, ct));

        [HttpPost("findWebProductPhoto")]
        public async Task<IActionResult> findWebProductPhoto([FromBody] WebIdRequest request, CancellationToken ct) =>
            Ok(await iweb.findWebProductPhoto(request.id, ct));

        [HttpPost("deleteWebProduct")]
        public IActionResult deleteWebProduct([FromBody] WebIdRequest request) => Ok(iweb.deleteWebProduct(request.id));

        // Enquiries
        [HttpPost("getWebEnquiries")]
        public IActionResult getWebEnquiries([FromBody] WebEnquiryFilter filter) => Ok(iweb.getWebEnquiries(filter));

        [HttpPost("updateWebEnquiry")]
        public IActionResult updateWebEnquiry([FromBody] WebEnquiryUpdate request) => Ok(iweb.updateWebEnquiry(request));

        [HttpPost("deleteWebEnquiry")]
        public IActionResult deleteWebEnquiry([FromBody] WebIdRequest request) => Ok(iweb.deleteWebEnquiry(request.id));

        // Images (multipart/form-data, field "file") -> stored file name
        [HttpPost("uploadWebImage")]
        [RequestSizeLimit(6 * 1024 * 1024)]
        public async Task<IActionResult> uploadWebImage(IFormFile file)
        {
            try
            {
                var result = await iweb.saveWebImage(file);
                return result.message == "Success" ? Ok(result) : BadRequest(result);
            }
            catch (Exception ex)
            {
                return BadRequest(new WebImageResult { message = ex.Message });
            }
        }
    }
}
