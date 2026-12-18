using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Middleware
{
    /// <summary>
    /// Requests from the staff mobile app (X-Mobile-Key header) are refused with 403 unless the user's role has one of the
    /// screen keys in Mobile Menu Allocation (admins always pass). Web requests are not affected.
    /// </summary>
    public class MobileMenuAttribute : TypeFilterAttribute
    {
        public MobileMenuAttribute(params string[] keys) : base(typeof(MobileMenuFilter))
        {
            Arguments = new object[] { keys };
        }
    }

    public class MobileMenuFilter : IActionFilter
    {
        private readonly string[] keys;
        private readonly IMobileMenu imm;

        public MobileMenuFilter(string[] keys, IMobileMenu imm)
        {
            this.keys = keys;
            this.imm = imm;
        }

        public void OnActionExecuting(ActionExecutingContext context)
        {
            var result = MobileMenuGuard.Check(context.HttpContext, imm, keys);
            if (result != null) context.Result = result;
        }

        public void OnActionExecuted(ActionExecutedContext context) { }
    }

    public static class MobileMenuGuard
    {
        public static bool IsMobileRequest(HttpContext http) =>
            !string.IsNullOrEmpty(http.Request.Headers["X-Mobile-Key"].ToString());

        /// <summary>Null when allowed, else a 403 result to return.</summary>
        public static IActionResult? Check(HttpContext http, IMobileMenu imm, params string[] keys)
        {
            if (!IsMobileRequest(http) || keys.Length == 0) return null;
            var user = http.User?.Identity?.Name ?? "";
            if (http.User?.Identity?.IsAuthenticated != true) return null; // [Authorize] answers 401
            if (imm.hasMobileMenu(user, keys)) return null;
            return new ObjectResult(new { ok = false, code = "NO_MOBILE_ACCESS", id = 0, message = "Your role does not have this screen in the mobile app. Ask the admin (Masters > Mobile Menu Allocation)." })
            { StatusCode = StatusCodes.Status403Forbidden };
        }
    }
}
