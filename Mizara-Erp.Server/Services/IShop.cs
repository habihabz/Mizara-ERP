using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IShop
    {
        DbResult createOrUpdateShop(Shop shop);
        DbResult deleteShop(int id);
        Shop getShop(int id);
        public List<Shop> getShops();
    }
}
