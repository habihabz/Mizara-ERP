using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IDailyCash
    {
        List<DailyCash> getDailyCashList(DailyCashFilter filter);
        DailyCash getDailyCash(DailyCashKey key);
        List<DailyCashBank> getDailyCashBanks(DailyCashKey key);
        DbResult createOrUpdateDailyCash(DailyCash dailyCash, int user);
        DbResult deleteDailyCash(int id);
        DbResult getShopCollectionAccount(int shop);
        DbResult setShopCollectionAccount(int shop, int account);
    }
}
