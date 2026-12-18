using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>Mobile Menu Allocation: staff-app screens per role (ERP page) and the signed-in user's screens (app).</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class MobileMenuController : ControllerBase
    {
        private readonly IMobileMenu imm;
        private readonly ILogger<MobileMenuController> logger;

        public MobileMenuController(IMobileMenu _imm, ILogger<MobileMenuController> _logger)
        {
            imm = _imm;
            logger = _logger;
        }

        private IActionResult run<T>(Func<T> f, string what)
        {
            try { return Ok(f()); }
            catch (Exception e)
            {
                logger.LogError(e, "MobileMenu {What} failed", what);
                return BadRequest(new DbResult { id = 0, message = "Could not " + what + ": " + e.Message });
            }
        }

        [HttpPost("getMobileRoleMenus")]
        public IActionResult getMobileRoleMenus([FromBody] int role) => run(() => imm.getMobileRoleMenus(role), "load the screens");

        [HttpPost("saveMobileRoleMenus")]
        public IActionResult saveMobileRoleMenus([FromBody] MobileRoleMenuSave save) => run(() => imm.saveMobileRoleMenus(save), "save the screens");

        /// <summary>The app calls this after sign-in: allowed screens in home-page order.</summary>
        [HttpPost("getMyMobileMenus")]
        public IActionResult getMyMobileMenus() => run(() => imm.getMyMobileMenus(User.Identity?.Name ?? ""), "load your screens");
    }
}
