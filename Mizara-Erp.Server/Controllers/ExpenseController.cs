using Mizara_Erp.Server.Middleware;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    [MobileMenu("expenses", "add_expense")]
    public class ExpenseController : ControllerBase
    {
        private readonly IExpense iex;

        public ExpenseController(IExpense _iex)
        {
            iex = _iex;
        }

        [HttpPost("getExpenses")]
        [Authorize]
        public IActionResult getExpenses([FromBody] ExpenseFilter filter)
        {
            return Ok(iex.getExpenses(filter));
        }

        [HttpPost("getExpense")]
        [Authorize]
        public IActionResult getExpense([FromBody] int id)
        {
            return Ok(iex.getExpense(id));
        }

        [HttpPost("createOrUpdateExpense")]
        [Authorize]
        public IActionResult createOrUpdateExpense([FromBody] Expense expense)
        {
            return Ok(iex.createOrUpdateExpense(expense));
        }

        [HttpPost("deleteExpense")]
        [Authorize]
        public IActionResult deleteExpense([FromBody] int id)
        {
            return Ok(iex.deleteExpense(id));
        }
    }
}
