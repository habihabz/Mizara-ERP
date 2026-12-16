using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class EmployeeController : ControllerBase
    {
        private readonly ILogger<EmployeeController> logger;
        private readonly IEmployee iemployee;

        public EmployeeController(ILogger<EmployeeController> _logger, IEmployee _iemployee)
        {
            logger = _logger;
            iemployee = _iemployee;
        }

        [HttpPost("getEmployees")]
        [Authorize]
        public List<Employee> getEmployees()
        {
            List<Employee> employees = iemployee.getEmployees();
            return employees;
        }

        [HttpPost("getEmployee")]
        [Authorize]
        public Employee getEmployee([FromBody] int id)
        {
            Employee employee = iemployee.getEmployee(id);
            return employee;
        }

        [HttpPost("createOrUpdateEmployee")]
        [Authorize]
        public DbResult createOrUpdateEmployee([FromBody] Employee employee)
        {
            DbResult dbResult = iemployee.createOrUpdateEmployee(employee);
            return dbResult;
        }

        [HttpPost("deleteEmployee")]
        [Authorize]
        public DbResult deleteEmployee([FromBody] int id)
        {
            DbResult dbResult = iemployee.deleteEmployee(id);
            return dbResult;
        }
    }
}
