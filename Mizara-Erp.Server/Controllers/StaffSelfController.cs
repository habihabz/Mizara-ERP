using System.Net;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Middleware;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// Staff self-service: every logged-in staff member sees only their own attendance, pay, advances, purchases and
    /// payslips, and starts / ends only their own day (start only inside the shop: GPS geofence or the shop's internet IP).
    /// Release / shop-location actions are for supervisors.
    /// </summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class StaffSelfController : ControllerBase
    {
        private readonly IStaffSelf iself;
        private readonly ILogger<StaffSelfController> logger;

        public StaffSelfController(IStaffSelf _iself, ILogger<StaffSelfController> _logger)
        {
            iself = _iself;
            logger = _logger;
        }

        private string username => User.Identity?.Name ?? "";

        /// <summary>Public IP of the caller (real client IP: forwarded headers are applied in Program.cs).</summary>
        private string clientIp()
        {
            var ip = HttpContext.Connection.RemoteIpAddress;
            if (ip == null) return "";
            if (ip.IsIPv4MappedToIPv6) ip = ip.MapToIPv4();
            return ip.ToString();
        }

        private IActionResult run<T>(Func<T> f, string what)
        {
            try { return Ok(f()); }
            catch (Exception e)
            {
                logger.LogError(e, "StaffSelf {What} failed", what);
                return BadRequest(new DbResult { id = 0, message = "Could not " + what + ": " + e.Message });
            }
        }

        /// <summary>{ supervisor, attendance }: supervisor = admin or StaffSupervisor (salary too); attendance = also AttendanceManager — the app shows the staff-wide screens only then.</summary>
        [HttpPost("amISupervisor")]
        public IActionResult amISupervisor() => run(() => new { supervisor = iself.isSupervisor(username), attendance = iself.canManageAttendance(username) }, "check your rights");

        /// <summary>Today's attendance of every staff member, earlier days without an end time, recent corrections.</summary>
        [HttpPost("getAttendanceBoard")]
        [StaffSupervisor(attendance: true)]
        [MobileMenu("attendance")]
        public IActionResult getAttendanceBoard([FromBody] AttendanceBoardFilter filter) => run(() => iself.getAttendanceBoard(filter?.date, filter?.shop ?? 0), "load the attendance board");

        [HttpPost("getMyStaffHome")]
        [MobileMenu("my_attendance")]
        public IActionResult getMyStaffHome([FromBody] MyStaffHomeFilter filter) => run(() => iself.getMyStaffHome(username, filter?.month), "load your attendance");

        [HttpPost("startMyAttendance")]
        [MobileMenu("my_attendance")]
        public IActionResult startMyAttendance([FromBody] SelfAttendanceInput input) => run(() => iself.startMyAttendance(username, input ?? new(), clientIp()), "start your day");

        [HttpPost("endMyAttendance")]
        [MobileMenu("my_attendance")]
        public IActionResult endMyAttendance([FromBody] SelfAttendanceInput input) => run(() => iself.endMyAttendance(username, input ?? new(), clientIp()), "end your day");

        /// <summary>Own payslip, or anyone's for a supervisor (checked in dbo.getSalarySlip).</summary>
        [HttpPost("getSalarySlip")]
        public IActionResult getSalarySlip([FromBody] int id) => run(() => iself.getSalarySlip(id, username), "load the payslip");

        [HttpPost("releaseSalary")]
        [StaffSupervisor]
        [MobileMenu("staff_salary")]
        public IActionResult releaseSalary([FromBody] SalaryReleaseInput input) => run(() => iself.releaseSalary(input, username), "release the salary");

        [HttpPost("unreleaseSalary")]
        [StaffSupervisor]
        [MobileMenu("staff_salary")]
        public IActionResult unreleaseSalary([FromBody] int id) => run(() => iself.unreleaseSalary(id), "undo the release");

        [HttpPost("getShopLocations")]
        [StaffSupervisor]
        public IActionResult getShopLocations() => run(() => iself.getShopLocations(), "load shop locations");

        [HttpPost("updateShopLocation")]
        [StaffSupervisor]
        public IActionResult updateShopLocation([FromBody] ShopLocation shop) => run(() => iself.updateShopLocation(shop, username), "save the shop location");

        /// <summary>The public IP this request comes from — used to fill the shop Wi-Fi IP while standing in the shop.</summary>
        [HttpPost("whatIsMyIp")]
        public IActionResult whatIsMyIp() => Ok(new { ip = clientIp() });
    }
}
