using Mizara_Erp.Server.Middleware;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    [MobileMenu("attendance", "staff_salary")]
    [StaffSupervisor(attendance: true)]
    public class AttendanceController : ControllerBase
    {
        private readonly ILogger<AttendanceController> logger;
        private readonly IAttendance ia;

        public AttendanceController(ILogger<AttendanceController> _logger, IAttendance _ia)
        {
            logger = _logger;
            ia = _ia;
        }

        [HttpPost("getAttendances")]
        [Authorize]
        public IActionResult getAttendances([FromBody] AttendanceFilter filter)
        {
            return Ok(ia.getAttendances(filter));
        }

        [HttpPost("getAttendance")]
        [Authorize]
        public IActionResult getAttendance([FromBody] int id)
        {
            return Ok(ia.getAttendance(id));
        }

        [HttpPost("createOrUpdateAttendance")]
        [Authorize]
        public IActionResult createOrUpdateAttendance([FromBody] Attendance attendance)
        {
            return Ok(ia.createOrUpdateAttendance(attendance));
        }

        [HttpPost("deleteAttendance")]
        [Authorize]
        public IActionResult deleteAttendance([FromBody] int id)
        {
            return Ok(ia.deleteAttendance(id));
        }

        /// <summary>Bulk import from Excel: save=false checks the rows, save=true saves them (all or nothing).</summary>
        [HttpPost("importAttendance")]
        [Authorize]
        public IActionResult importAttendance([FromBody] AttendanceImportInput input)
        {
            try
            {
                if (input?.rows == null || input.rows.Count == 0) return BadRequest(new { message = "The file has no rows" });
                if (input.rows.Count > 5000) return BadRequest(new { message = "Import at most 5000 rows at a time" });
                return Ok(ia.importAttendance(input, User.Identity?.Name ?? ""));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "importAttendance failed");
                return BadRequest(new { message = ex.Message });
            }
        }
    }
}
