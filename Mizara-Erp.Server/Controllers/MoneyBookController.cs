using Mizara_Erp.Server.Middleware;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>Money book: pots, movements, manual entries and the month-end journal for the offline ERP.</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class MoneyBookController : ControllerBase
    {
        private readonly IMoneyBook imb;
        private readonly ILogger<MoneyBookController> logger;

        public MoneyBookController(IMoneyBook _imb, ILogger<MoneyBookController> _logger)
        {
            imb = _imb;
            logger = _logger;
        }

        private string user => User.Identity?.Name ?? "";

        private IActionResult run<T>(Func<T> f, string what)
        {
            try { return Ok(f()); }
            catch (Exception e)
            {
                logger.LogError(e, "MoneyBook {What} failed", what);
                return BadRequest(new DbResult { id = 0, message = "Could not " + what + ": " + e.Message });
            }
        }

        [HttpPost("getMoneyPots")]
        [MobileMenu("money_book", "expenses", "add_expense", "cash_bank", "purchases", "new_purchase", "daily_cash", "staff_salary")]
        public IActionResult getMoneyPots([FromBody] MoneyBookFilter filter) => run(() => imb.getMoneyPots(filter), "load the pots");

        [HttpPost("getMoneyBook")]
        [MobileMenu("money_book")]
        public IActionResult getMoneyBook([FromBody] MoneyBookFilter filter) => run(() => imb.getMoneyBook(filter), "load the money book");

        [HttpPost("getMoneyBookJournal")]
        [MobileMenu("money_book")]
        public IActionResult getMoneyBookJournal([FromBody] MoneyBookFilter filter) => run(() => imb.getMoneyBookJournal(filter), "build the journal");

        [HttpPost("getMoneyNotes")]
        [MobileMenu("money_book", "purchases", "new_purchase", "staff_salary", "daily_cash")]
        public IActionResult getMoneyNotes([FromBody] MoneyBookFilter filter) => run(() => imb.getMoneyNotes(filter), "count the notes");

        [HttpPost("getMoneyEntry")]
        [MobileMenu("money_book")]
        public IActionResult getMoneyEntry([FromBody] int id) => run(() => imb.getMoneyEntry(id), "load the entry");

        [HttpPost("saveMoneyPot")]
        [MobileMenu("money_book")]
        public IActionResult saveMoneyPot([FromBody] MoneyPotInput pot) => run(() => imb.saveMoneyPot(pot, user), "save the pot");

        [HttpPost("createOrUpdateMoneyEntry")]
        [MobileMenu("money_book")]
        public IActionResult createOrUpdateMoneyEntry([FromBody] MoneyEntryInput entry) => run(() => imb.createOrUpdateMoneyEntry(entry, user), "save the entry");

        [HttpPost("deleteMoneyEntry")]
        [MobileMenu("money_book")]
        public IActionResult deleteMoneyEntry([FromBody] int id) => run(() => imb.deleteMoneyEntry(id), "delete the entry");
    }
}
