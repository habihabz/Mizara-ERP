using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Repository;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.Data;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class ReportController : ControllerBase
    {
        private readonly ILogger<ReportController> logger;
        private readonly IReport ireport;

        public ReportController(ILogger<ReportController> _logger, IReport _ireport)
        {
            logger = _logger;
            ireport = _ireport;
        }

        // Pattern for every report endpoint:
        //
        // [HttpPost("getSalesReport")]
        // [Authorize]
        // public ActionResult getSalesReport([FromBody] ReportParms reportParms)
        // {
        //     try
        //     {
        //         DataTable datatable = ireport.getSalesReport(reportParms);
        //         return Ok(new DataTableConvert().ConvertDataTableToList(datatable));
        //     }
        //     catch (Exception ex)
        //     {
        //         logger.LogError(ex, "Error in getSalesReport");
        //         return BadRequest(new { message = ex.Message });
        //     }
        // }

        [HttpPost("getHrDashboard")]
        [Authorize]
        public ActionResult getHrDashboard([FromBody] ReportParms reportParms)
        {
            try
            {
                DataTable datatable = ireport.getHrDashboard(reportParms);
                return Ok(new DataTableConvert().ConvertDataTableToList(datatable));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in getHrDashboard");
                return BadRequest(new { message = ex.Message });
            }
        }

        // Staff mobile app home screen (rp_shop: 0 = all shops)
        [HttpPost("getMobileDashboard")]
        [Authorize]
        public ActionResult getMobileDashboard([FromBody] ReportParms reportParms)
        {
            try
            {
                DataTable datatable = ireport.getMobileDashboard(reportParms);
                return Ok(new DataTableConvert().ConvertDataTableToList(datatable));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error in getMobileDashboard");
                return BadRequest(new { message = ex.Message });
            }
        }
    }
}
