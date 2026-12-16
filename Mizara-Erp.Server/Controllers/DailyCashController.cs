using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class DailyCashController : ControllerBase
    {
        private readonly IDailyCash idc;

        public DailyCashController(IDailyCash _idc)
        {
            idc = _idc;
        }

        [HttpPost("getDailyCashList")]
        [Authorize]
        public IActionResult getDailyCashList([FromBody] DailyCashFilter filter)
        {
            return Ok(idc.getDailyCashList(filter));
        }

        [HttpPost("getDailyCash")]
        [Authorize]
        public IActionResult getDailyCash([FromBody] DailyCashKey key)
        {
            return Ok(idc.getDailyCash(key));
        }

        [HttpPost("getDailyCashBanks")]
        [Authorize]
        public IActionResult getDailyCashBanks([FromBody] DailyCashKey key)
        {
            return Ok(idc.getDailyCashBanks(key));
        }

        [HttpPost("createOrUpdateDailyCash")]
        [Authorize]
        public IActionResult createOrUpdateDailyCash([FromBody] DailyCash dailyCash)
        {
            return Ok(idc.createOrUpdateDailyCash(dailyCash, dailyCash.dc_upd_by ?? 0));
        }

        [HttpPost("deleteDailyCash")]
        [Authorize]
        public IActionResult deleteDailyCash([FromBody] int id)
        {
            return Ok(idc.deleteDailyCash(id));
        }
    }
}
