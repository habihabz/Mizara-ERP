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

        /// <summary>Supplier payments entered in the ERP (shop 0 = all) dated from_date .. to_date, newest first.</summary>
        [HttpPost("getPayments")]
        [Authorize]
        public IActionResult getPayments([FromBody] PurchaseAdvanceFilter filter)
        {
            try
            {
                return Ok(ipa.getSupplierPayments(filter ?? new PurchaseAdvanceFilter()));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in SupplierPayment getPayments");
                return BadRequest(new { message = "Could not load supplier payments" });
            }
        }

        [HttpPost("createOrUpdatePayment")]
        [Authorize]
        public IActionResult createOrUpdatePayment([FromBody] SupplierPaymentEntry payment)
        {
            try
            {
                return Ok(ipa.createOrUpdateSupplierPayment(payment));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in SupplierPayment createOrUpdatePayment");
                return BadRequest(new DbResult { id = 0, message = "Could not save the payment" });
            }
        }

        [HttpPost("deletePayment")]
        [Authorize]
        public IActionResult deletePayment([FromBody] int id)
        {
            try
            {
                return Ok(ipa.deleteSupplierPayment(id));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in SupplierPayment deletePayment");
                return BadRequest(new DbResult { id = 0, message = "Could not delete the payment" });
            }
        }

        [HttpPost("markPosted")]
        [Authorize]
        public IActionResult markPosted([FromBody] SupplierPaymentPostRequest request)
        {
            try
            {
                return Ok(ipa.markSupplierPaymentPosted(request));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in SupplierPayment markPosted");
                return BadRequest(new DbResult { id = 0, message = "Could not change the posted mark" });
            }
        }
    }
}
