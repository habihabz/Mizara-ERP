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
    }
}
