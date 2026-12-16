using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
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

        public QbizoController(ILogger<QbizoController> _logger, IQbizo _iqbizo)
        {
            logger = _logger;
            iqbizo = _iqbizo;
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
