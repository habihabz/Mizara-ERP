using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IShop
    {
        DbResult createOrUpdateShop(Shop shop);
        DbResult deleteShop(int id);
        Shop getShop(int id);
        public List<Shop> getShops();

        // legal documents (Option "ShopDocuments" or admin — checked in the SPs)
        bool canSeeDocuments(string username);
        List<ShopDocument> getShopDocuments(int shop, string username);
        DbResult createOrUpdateShopDocument(ShopDocument doc, string username);
        DbResult deleteShopDocument(int id, string username);
        Task<ShopFileResult> saveDocumentFile(IFormFile file);
        /// <summary>Full path and original name of a document the user may open, or null.</summary>
        (string path, string name)? getDocumentFile(int id, string username);
    }
}
