using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IMoneyBook
    {
        List<Dictionary<string, object?>> getMoneyPots(MoneyBookFilter filter);
        MoneyBookResult getMoneyBook(MoneyBookFilter filter);
        MoneyBookResult getMoneyBookJournal(MoneyBookFilter filter);
        MoneyBookResult getMoneyNotes(MoneyBookFilter filter);
        Dictionary<string, object?>? getMoneyEntry(int id);
        DbResult saveMoneyPot(MoneyPotInput pot, string username);
        DbResult createOrUpdateMoneyEntry(MoneyEntryInput entry, string username);
        DbResult deleteMoneyEntry(int id);
    }
}
