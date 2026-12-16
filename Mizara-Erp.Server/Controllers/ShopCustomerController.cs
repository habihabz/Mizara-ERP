using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>ERP (staff) view of online-shop customers: menu Online Shop > Shop Customers.</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class ShopCustomerController : ControllerBase
    {
        private readonly IStoreAccount iacc;

        public ShopCustomerController(IStoreAccount _iacc)
        {
            iacc = _iacc;
        }

        public class SearchRequest { public string? search { get; set; } }
        public class IdRequest { public int id { get; set; } }
        public class ActiveRequest { public int id { get; set; } public string? active { get; set; } }

        [HttpPost("getShopCustomers")]
        public IActionResult getShopCustomers([FromBody] SearchRequest r) => Ok(iacc.getShopCustomers(r.search ?? ""));

        [HttpPost("getAddresses")]
        public IActionResult getAddresses([FromBody] IdRequest r) => Ok(iacc.getAddresses(r.id));

        [HttpPost("setActive")]
        public IActionResult setActive([FromBody] ActiveRequest r) => Ok(iacc.setShopCustomerActive(r.id, r.active != "N"));
    }
}
