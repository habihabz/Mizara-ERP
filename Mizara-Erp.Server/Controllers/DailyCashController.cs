using Mizara_Erp.Server.Middleware;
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
        [MobileMenu("daily_cash")]
        public IActionResult getDailyCashList([FromBody] DailyCashFilter filter)
        {
            return Ok(idc.getDailyCashList(filter));
        }

        [HttpPost("getDailyCash")]
        [Authorize]
        [MobileMenu("daily_cash")]
        public IActionResult getDailyCash([FromBody] DailyCashKey key)
        {
            return Ok(idc.getDailyCash(key));
        }

        [HttpPost("getDailyCashBanks")]
        [Authorize]
        [MobileMenu("daily_cash")]
        public IActionResult getDailyCashBanks([FromBody] DailyCashKey key)
        {
            return Ok(idc.getDailyCashBanks(key));
        }

        [HttpPost("createOrUpdateDailyCash")]
        [Authorize]
        [MobileMenu("daily_cash")]
        public IActionResult createOrUpdateDailyCash([FromBody] DailyCash dailyCash)
        {
            return Ok(idc.createOrUpdateDailyCash(dailyCash, dailyCash.dc_upd_by ?? 0));
        }

        /// <summary>The shop's daily collection account: { shop } → { id = account (0 none), message = name }.</summary>
        [HttpPost("getCollectionAccount")]
        [Authorize]
        [MobileMenu("daily_cash")]
        public IActionResult getCollectionAccount([FromBody] CollectionAccountInput input)
        {
            return Ok(idc.getShopCollectionAccount(input.shop));
        }

        [HttpPost("setCollectionAccount")]
        [Authorize]
        [MobileMenu("daily_cash")]
        public IActionResult setCollectionAccount([FromBody] CollectionAccountInput input)
        {
            return Ok(idc.setShopCollectionAccount(input.shop, input.account));
        }

        [HttpPost("deleteDailyCash")]
        [Authorize]
        [MobileMenu("daily_cash")]
        public IActionResult deleteDailyCash([FromBody] int id)
        {
            return Ok(idc.deleteDailyCash(id));
        }
    }
}
