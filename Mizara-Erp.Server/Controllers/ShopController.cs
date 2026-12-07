using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class ShopController : ControllerBase
    {
        private readonly ILogger<ShopController> logger;
        private readonly IUser iuser;
        private readonly IShop ishop;

        public ShopController(ILogger<ShopController> _logger,IUser _iuser,IShop _ishop)
        {
            logger = _logger;
            iuser = _iuser;
            ishop = _ishop;

        }
        [HttpPost("getShops")]
        [Authorize]
        public List<Shop> getShops()
        {
            List<Shop> shops =new List<Shop>();
            shops = ishop.getShops();
            return shops;
        }

        [HttpPost("deleteShop")]
        [Authorize]
        public DbResult deleteShop([FromBody] int id)
        {
            DbResult dbResult=new DbResult();
            dbResult = ishop.deleteShop(id);
            return dbResult;
        }

        [HttpPost("getShop")]
        [Authorize]
        public Shop getShop([FromBody] int id)
        {
            Shop shop = new Shop();
            shop = ishop.getShop(id);
            return shop;
        }
        [HttpPost("createOrUpdateShop")]
        [Authorize]
        public DbResult createOrUpdateShop([FromBody] Shop shop)
        {
            DbResult dbResult = new DbResult();
            dbResult = ishop.createOrUpdateShop(shop);
            return dbResult;
        }


    }
}
