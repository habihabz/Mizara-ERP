using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class PayrollReportController : ControllerBase
    {
        private readonly IPayrollReport ip;

        public PayrollReportController(IPayrollReport _ip)
        {
            ip = _ip;
        }

        [HttpPost("getPayrollReport")]
        [Authorize]
        public IActionResult getPayrollReport([FromBody] PayrollFilter filter)
        {
            return Ok(ip.getPayrollReport(filter));
        }
    }
}
