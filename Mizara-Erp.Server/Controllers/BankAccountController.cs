using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class BankAccountController : ControllerBase
    {
        private readonly IBankAccount iba;

        public BankAccountController(IBankAccount _iba)
        {
            iba = _iba;
        }

        [HttpPost("getBankAccounts")]
        [Authorize]
        public IActionResult getBankAccounts([FromBody] int shop)
        {
            return Ok(iba.getBankAccounts(shop));
        }

        [HttpPost("getBankAccount")]
        [Authorize]
        public IActionResult getBankAccount([FromBody] int id)
        {
            return Ok(iba.getBankAccount(id));
        }

        [HttpPost("createOrUpdateBankAccount")]
        [Authorize]
        public IActionResult createOrUpdateBankAccount([FromBody] BankAccount bankAccount)
        {
            return Ok(iba.createOrUpdateBankAccount(bankAccount));
        }

        [HttpPost("deleteBankAccount")]
        [Authorize]
        public IActionResult deleteBankAccount([FromBody] int id)
        {
            return Ok(iba.deleteBankAccount(id));
        }

        [HttpPost("getBankLedger")]
        [Authorize]
        public IActionResult getBankLedger([FromBody] BankLedgerFilter filter)
        {
            return Ok(iba.getBankLedger(filter));
        }
    }
}
