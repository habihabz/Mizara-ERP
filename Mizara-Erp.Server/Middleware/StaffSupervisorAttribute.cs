using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Middleware
{
    /// <summary>
    /// Only admins or roles with the "StaffSupervisor" option (Menu Allocation, HR) may call the action: they enter and
    /// edit everyone's attendance, advances, staff purchases and release salaries. Other staff use StaffSelfController.
    /// Applies to web and mobile requests.
    /// </summary>
    public class StaffSupervisorAttribute : TypeFilterAttribute
    {
        /// <param name="attendance">true = also allow the "AttendanceManager" option (see / fix everyone's attendance only).</param>
        public StaffSupervisorAttribute(bool attendance = false) : base(typeof(StaffSupervisorFilter))
        {
            Arguments = new object[] { attendance };
        }
    }

    public class StaffSupervisorFilter : IActionFilter
    {
        private readonly IStaffSelf iself;
        private readonly bool attendance;
        public StaffSupervisorFilter(bool attendance, IStaffSelf iself) { this.attendance = attendance; this.iself = iself; }

        public void OnActionExecuting(ActionExecutingContext context)
        {
            var http = context.HttpContext;
            if (http.User?.Identity?.IsAuthenticated != true) return; // [Authorize] answers
            var user = http.User.Identity?.Name ?? "";
            if (attendance ? iself.canManageAttendance(user) : iself.isSupervisor(user)) return;
            context.Result = new ObjectResult(new { ok = false, code = "NOT_SUPERVISOR", id = 0, message = attendance
                ? "Only an attendance manager, supervisor or admin can do this (Menu Allocation > HR > Attendance Manager)."
                : "Only a supervisor or admin can do this (Menu Allocation > HR > Staff Supervisor)." })
            { StatusCode = StatusCodes.Status403Forbidden };
        }

        public void OnActionExecuted(ActionExecutedContext context) { }
    }
}
