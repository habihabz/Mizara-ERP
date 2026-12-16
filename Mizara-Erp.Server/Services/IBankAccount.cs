using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IBankAccount
    {
        List<BankAccount> getBankAccounts(int shop);
        BankAccount getBankAccount(int id);
        DbResult createOrUpdateBankAccount(BankAccount bankAccount);
        DbResult deleteBankAccount(int id);
        List<BankLedger> getBankLedger(BankLedgerFilter filter);
    }
}
