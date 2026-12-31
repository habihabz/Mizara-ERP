using Mizara_Erp.Server.Middleware;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>Salary advances, staff purchases (Qbizo till bills), incentives & bonus and the monthly salary sheet.</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    [MobileMenu("staff_salary")]
    [StaffSupervisor]
    public class StaffSalaryController : ControllerBase
    {
        private readonly IStaffSalary iss;
        private readonly ILogger<StaffSalaryController> logger;

        public StaffSalaryController(IStaffSalary _iss, ILogger<StaffSalaryController> _logger)
        {
            iss = _iss;
            logger = _logger;
        }

        private IActionResult run<T>(Func<T> f, string what)
        {
            try { return Ok(f()); }
            catch (Exception e)
            {
                logger.LogError(e, "StaffSalary {What} failed", what);
                return BadRequest(new DbResult { id = 0, message = "Could not " + what + ": " + e.Message });
            }
        }

        [HttpPost("getSalarySheet")]
        public IActionResult getSalarySheet([FromBody] StaffSalaryFilter filter) => run(() => iss.getSalarySheet(filter), "load the salary sheet");

        [HttpPost("getSalaryAdvances")]
        public IActionResult getSalaryAdvances([FromBody] StaffSalaryFilter filter) => run(() => iss.getSalaryAdvances(filter), "load advances");

        [HttpPost("createOrUpdateSalaryAdvance")]
        public IActionResult createOrUpdateSalaryAdvance([FromBody] SalaryAdvance advance) => run(() => iss.createOrUpdateSalaryAdvance(advance), "save the advance");

        [HttpPost("deleteSalaryAdvance")]
        public IActionResult deleteSalaryAdvance([FromBody] int id) => run(() => iss.deleteSalaryAdvance(id), "delete the advance");

        [HttpPost("getStaffPurchases")]
        public IActionResult getStaffPurchases([FromBody] StaffSalaryFilter filter) => run(() => iss.getStaffPurchases(filter), "load staff purchases");

        [HttpPost("createOrUpdateStaffPurchase")]
        public IActionResult createOrUpdateStaffPurchase([FromBody] StaffPurchase purchase) => run(() => iss.createOrUpdateStaffPurchase(purchase), "save the staff purchase");

        [HttpPost("deleteStaffPurchase")]
        public IActionResult deleteStaffPurchase([FromBody] int id) => run(() => iss.deleteStaffPurchase(id), "delete the staff purchase");

        [HttpPost("getSalaryAdditions")]
        public IActionResult getSalaryAdditions([FromBody] StaffSalaryFilter filter) => run(() => iss.getSalaryAdditions(filter), "load incentives and bonus");

        [HttpPost("createOrUpdateSalaryAddition")]
        public IActionResult createOrUpdateSalaryAddition([FromBody] SalaryAddition addition) => run(() => iss.createOrUpdateSalaryAddition(addition), "save the incentive / bonus");

        [HttpPost("deleteSalaryAddition")]
        public IActionResult deleteSalaryAddition([FromBody] int id) => run(() => iss.deleteSalaryAddition(id), "delete the incentive / bonus");
    }
}
