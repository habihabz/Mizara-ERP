using Mizara_Erp.Server.Middleware;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.StaticFiles;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    [MobileMenu("purchases", "new_purchase")]
    public class PurchaseAdvanceController : ControllerBase
    {
        private readonly IPurchaseAdvance ipa;

        public PurchaseAdvanceController(IPurchaseAdvance _ipa)
        {
            ipa = _ipa;
        }

        [HttpPost("getPurchaseAdvances")]
        [Authorize]
        public IActionResult getPurchaseAdvances([FromBody] PurchaseAdvanceFilter filter)
        {
            return Ok(ipa.getPurchaseAdvances(filter));
        }

        [HttpPost("getPurchaseAdvance")]
        [Authorize]
        public IActionResult getPurchaseAdvance([FromBody] int id)
        {
            return Ok(ipa.getPurchaseAdvance(id));
        }

        [HttpPost("getPurchaseAdvanceBills")]
        [Authorize]
        public IActionResult getPurchaseAdvanceBills([FromBody] int id)
        {
            return Ok(ipa.getPurchaseAdvanceBills(id));
        }

        [HttpPost("getPurchaseAdvanceExpenses")]
        [Authorize]
        public IActionResult getPurchaseAdvanceExpenses([FromBody] int id)
        {
            return Ok(ipa.getPurchaseAdvanceExpenses(id));
        }

        [HttpPost("createOrUpdatePurchaseAdvance")]
        [Authorize]
        public IActionResult createOrUpdatePurchaseAdvance([FromBody] PurchaseAdvance advance)
        {
            return Ok(ipa.createOrUpdatePurchaseAdvance(advance));
        }

        [HttpPost("deletePurchaseAdvance")]
        [Authorize]
        public IActionResult deletePurchaseAdvance([FromBody] int id)
        {
            return Ok(ipa.deletePurchaseAdvance(id));
        }

        [HttpPost("getPurchaseAdvanceJournal")]
        [Authorize]
        public IActionResult getPurchaseAdvanceJournal([FromBody] int id)
        {
            return Ok(ipa.getPurchaseAdvanceJournal(id));
        }

        [HttpPost("markPurchaseAdvancePosted")]
        [Authorize]
        public IActionResult markPurchaseAdvancePosted([FromBody] PurchasePostRequest request)
        {
            return Ok(ipa.markPurchaseAdvancePosted(request));
        }

        // Bill copy upload (multipart/form-data, field "file"): returns the stored name to send with the bill row.
        [HttpPost("uploadBill")]
        [Authorize]
        [RequestSizeLimit(11 * 1024 * 1024)]
        public async Task<IActionResult> uploadBill(IFormFile file)
        {
            try
            {
                var result = await ipa.saveBillFile(file);
                return result.message == "Success" ? Ok(result) : BadRequest(result);
            }
            catch (Exception ex)
            {
                return BadRequest(new BillFileResult { message = ex.Message });
            }
        }

        // Bill copy download (authorized; the client opens it as a blob).
        [HttpPost("getBillFile")]
        [Authorize]
        public IActionResult getBillFile([FromBody] BillFileRequest request)
        {
            var path = ipa.getBillFilePath(request?.file_path ?? "");
            if (path == null) return NotFound();
            if (!new FileExtensionContentTypeProvider().TryGetContentType(path, out var contentType))
                contentType = "application/octet-stream";
            return PhysicalFile(path, contentType);
        }
    }
}
