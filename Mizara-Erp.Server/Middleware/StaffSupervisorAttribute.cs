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
        public StaffSupervisorAttribute() : base(typeof(StaffSupervisorFilter)) { }
    }

    public class StaffSupervisorFilter : IActionFilter
    {
        private readonly IStaffSelf iself;
        public StaffSupervisorFilter(IStaffSelf iself) { this.iself = iself; }

        public void OnActionExecuting(ActionExecutingContext context)
        {
            var http = context.HttpContext;
            if (http.User?.Identity?.IsAuthenticated != true) return; // [Authorize] answers
            if (iself.isSupervisor(http.User.Identity?.Name ?? "")) return;
            context.Result = new ObjectResult(new { ok = false, code = "NOT_SUPERVISOR", id = 0, message = "Only a supervisor or admin can do this (Menu Allocation > HR > Staff Supervisor)." })
            { StatusCode = StatusCodes.Status403Forbidden };
        }

        public void OnActionExecuted(ActionExecutedContext context) { }
    }
}
