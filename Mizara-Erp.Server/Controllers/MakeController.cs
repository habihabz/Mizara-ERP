using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using static System.Net.Mime.MediaTypeNames;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class MakeController : ControllerBase
    {
        private readonly ILogger<MakeController> logger;
        private readonly IUser iuser;
        private readonly IMake imake;
        private readonly IRole irole;

        public MakeController(ILogger<MakeController> logger,IUser iuser, IMake imake,IRole irole)
        {
            this.logger = logger;
            this.iuser = iuser;
            this.imake = imake;
            this.irole = irole;

        }
        [HttpPost("getMakes")]
        [Authorize]
        public List<Make> getMakes()
        {
            List<Make> makes =new List<Make>();
            makes = imake.getMakes();
            return makes;
        }
        [HttpPost("deleteMake")]
        [Authorize]
        public DbResult deleteMake([FromBody] int id)
        {
            DbResult dbResult=new DbResult();
            dbResult = imake.deleteMake(id);
            return dbResult;
        }

        [HttpPost("getMake")]
        [Authorize]
        public Make getMake([FromBody] int id)
        {
            Make make = new Make();
            make = imake.getMake(id);
            return make;
        }
        [HttpPost("createOrUpdateMake")]
        [Authorize]
        public DbResult createOrUpdateMake([FromBody] Make make)
        {
            DbResult dbResult = new DbResult();
            dbResult = imake.createOrUpdateMake(make);
            return dbResult;
        }
    }
}
