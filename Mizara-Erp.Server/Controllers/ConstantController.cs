using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class ConstantController : ControllerBase
    {
        private readonly ILogger<ConstantController> logger;
        private readonly IAppConstant iconstant;

        public ConstantController(ILogger<ConstantController> _logger, IAppConstant _iconstant)
        {
            logger = _logger;
            iconstant = _iconstant;
        }

        [HttpPost("getConstants")]
        [Authorize]
        public ActionResult<List<AppConstant>> getConstants()
        {
            try
            {
                return Ok(iconstant.getConstants());
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in getConstants");
                return BadRequest(new { message = ex.Message });
            }
        }

        [HttpPost("getConstant")]
        [Authorize]
        public ActionResult<AppConstant> getConstant([FromBody] int id)
        {
            try
            {
                return Ok(iconstant.getConstant(id));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in getConstant");
                return BadRequest(new { message = ex.Message });
            }
        }

        [HttpPost("getConstantByKey")]
        [Authorize]
        public ActionResult<AppConstant> getConstantByKey([FromBody] string key)
        {
            try
            {
                return Ok(iconstant.getConstantByKey(key));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in getConstantByKey");
                return BadRequest(new { message = ex.Message });
            }
        }

        [HttpPost("createOrUpdateConstant")]
        [Authorize]
        public ActionResult<DbResult> createOrUpdateConstant([FromBody] AppConstant constant)
        {
            try
            {
                return Ok(iconstant.createOrUpdateConstant(constant));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in createOrUpdateConstant");
                return BadRequest(new DbResult { id = 0, message = ex.Message });
            }
        }

        [HttpPost("deleteConstant")]
        [Authorize]
        public ActionResult<DbResult> deleteConstant([FromBody] int id)
        {
            try
            {
                return Ok(iconstant.deleteConstant(id));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in deleteConstant");
                return BadRequest(new DbResult { id = 0, message = ex.Message });
            }
        }

        [HttpPost("updateConstantValue")]
        [Authorize]
        public ActionResult<DbResult> updateConstantValue([FromBody] AppConstant constant)
        {
            try
            {
                return Ok(iconstant.updateConstantValue(constant));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in updateConstantValue");
                return BadRequest(new DbResult { id = 0, message = ex.Message });
            }
        }
    }
}
