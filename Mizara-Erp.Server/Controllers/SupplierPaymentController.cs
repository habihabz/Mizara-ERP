using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Middleware;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// ERP side of the Supplier Payments report (Offline ERP > Supplier Payments, staff app from the Purchase Dashboard /
    /// Cash & Bank): supplier bills paid from purchase money. The page merges them with the Qbizo supplier accounts
    /// (Qbizo reports supplierPayments / supplierStatement) by supplier name.
    /// </summary>
    [Route("api/[controller]")]
    [ApiController]
    [MobileMenu("purchase_dash", "cash_bank", "purchases")]
    public class SupplierPaymentController : ControllerBase
    {
        private readonly IPurchaseAdvance ipa;
        private readonly ILogger<SupplierPaymentController> logger;

        public SupplierPaymentController(IPurchaseAdvance _ipa, ILogger<SupplierPaymentController> _logger)
        {
            ipa = _ipa;
            logger = _logger;
        }

        [HttpPost("getAdvancePayments")]
        [Authorize]
        public IActionResult getAdvancePayments([FromBody] PurchaseAdvanceFilter filter)
        {
            try
            {
                return Ok(ipa.getSupplierAdvancePayments(filter ?? new PurchaseAdvanceFilter()));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in SupplierPayment getAdvancePayments");
                return BadRequest(new { message = "Could not load the purchase money payments" });
            }
        }
    }
}
