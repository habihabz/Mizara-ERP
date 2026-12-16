using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>Who has been invited to the Mizara WhatsApp community (Offline ERP > Qbizo Customers).</summary>
    [Route("api/[controller]")]
    [ApiController]
    public class WhatsAppInviteController : ControllerBase
    {
        private readonly ILogger<WhatsAppInviteController> logger;
        private readonly IWhatsAppInvite iinvite;

        public WhatsAppInviteController(ILogger<WhatsAppInviteController> _logger, IWhatsAppInvite _iinvite)
        {
            logger = _logger;
            iinvite = _iinvite;
        }

        [HttpPost("getWhatsAppInvites")]
        [Authorize]
        public ActionResult<List<WhatsAppInvite>> getWhatsAppInvites()
        {
            try { return Ok(iinvite.getWhatsAppInvites()); }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in getWhatsAppInvites");
                return BadRequest(new { message = ex.Message });
            }
        }

        [HttpPost("createOrUpdateWhatsAppInvite")]
        [Authorize]
        public ActionResult<DbResult> createOrUpdateWhatsAppInvite([FromBody] WhatsAppInviteInput input)
        {
            try { return Ok(iinvite.createOrUpdateWhatsAppInvite(input)); }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in createOrUpdateWhatsAppInvite");
                return BadRequest(new DbResult { id = 0, message = ex.Message });
            }
        }

        [HttpPost("deleteWhatsAppInvite")]
        [Authorize]
        public ActionResult<DbResult> deleteWhatsAppInvite([FromBody] WhatsAppInviteInput input)
        {
            try { return Ok(iinvite.deleteWhatsAppInvite(input.wi_phone ?? string.Empty)); }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in deleteWhatsAppInvite");
                return BadRequest(new DbResult { id = 0, message = ex.Message });
            }
        }
    }
}
