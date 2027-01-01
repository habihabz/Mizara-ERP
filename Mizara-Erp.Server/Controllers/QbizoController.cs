using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Middleware;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// Offline ERP (Qbizo) reports read by the server over the WireGuard tunnel to the shop.
    /// Only named, read-only reports; only users whose role has the "qbizo-reports" menu (or admins).
    /// </summary>
    [Route("api/[controller]")]
    [ApiController]
    public class QbizoController : ControllerBase
    {
        private readonly ILogger<QbizoController> logger;
        private readonly IQbizo iqbizo;
        private readonly IMobileMenu imm;

        /// <summary>Staff-app screen(s) that use each till report; reports not listed (e.g. "summary" on the home page) are open to every app user with Qbizo access.</summary>
        private static readonly Dictionary<string, string[]> MobileScreens = new()
        {
            ["cashBank"] = new[] { "cash_bank" },
            ["supplierReorder"] = new[] { "reorder" },
            ["itemSearch"] = new[] { "items", "item_photos" },
            ["photoItems"] = new[] { "item_photos" },
            ["itemDetail"] = new[] { "items", "reorder" },
            ["bill"] = new[] { "staff_salary", "shop_sales" },
            ["payments"] = new[] { "shop_sales" },
            ["topItems"] = new[] { "shop_sales" },
            ["groups"] = new[] { "shop_sales" },
            ["salesMix"] = new[] { "shop_sales", "purchase_dash" },
            ["supplierSales"] = new[] { "shop_sales" },
            ["recentBills"] = new[] { "shop_sales" },
            ["salesInvoices"] = new[] { "shop_sales" },
            ["salesInvoiceLines"] = new[] { "shop_sales" },
            ["customers"] = new[] { "qbizo_customers" },
            ["ageing"] = new[] { "stock_ageing", "weekly_offers" },
            ["purchaseDash"] = new[] { "purchase_dash" },
            ["purchaseBill"] = new[] { "purchase_dash" },
            ["overPurchase"] = new[] { "purchase_dash" },
            ["slowMoving"] = new[] { "stock_ageing", "purchase_dash" },
            ["deadStock"] = new[] { "stock_ageing", "purchase_dash" },
            ["negativeStock"] = new[] { "stock_ageing", "purchase_dash" },
            ["ledger"] = new[] { "cash_bank" },
            ["supplierPayments"] = new[] { "purchase_dash", "cash_bank" },
            ["supplierStatement"] = new[] { "purchase_dash", "cash_bank" },
            ["supplierPaymentHistory"] = new[] { "purchase_dash", "cash_bank" },
            ["supplierNames"] = new[] { "purchases", "new_purchase" },
        };

        public QbizoController(ILogger<QbizoController> _logger, IQbizo _iqbizo, IMobileMenu _imm)
        {
            logger = _logger;
            iqbizo = _iqbizo;
            imm = _imm;
        }

        [HttpPost("getStatus")]
        [Authorize]
        public ActionResult<QbizoStatus> getStatus()
        {
            try
            {
                if (!iqbizo.hasAccess(User.Identity?.Name ?? "")) return Ok(new QbizoStatus { configured = false });
                return Ok(iqbizo.getStatus());
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in Qbizo getStatus");
                return BadRequest(new { message = ex.Message });
            }
        }

        [HttpPost("getReport")]
        [Authorize]
        public async Task<ActionResult<QbizoResult>> getReport([FromBody] QbizoReportRequest request, CancellationToken ct)
        {
            try
            {
                if (!iqbizo.hasAccess(User.Identity?.Name ?? ""))
                    return StatusCode(403, new QbizoResult { ok = false, code = "FORBIDDEN", message = "You do not have access to Qbizo reports" });
                if (MobileScreens.TryGetValue(request?.name ?? "", out var screens) && MobileMenuGuard.Check(HttpContext, imm, screens) is IActionResult denied)
                    return StatusCode(403, new QbizoResult { ok = false, code = "NO_MOBILE_ACCESS", message = "Your role does not have this screen in the mobile app." });
                return Ok(await iqbizo.runReport(request, ct));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in Qbizo getReport {name}", request?.name);
                return BadRequest(new QbizoResult { ok = false, code = "ERROR", message = ex.Message });
            }
        }
    }
}
