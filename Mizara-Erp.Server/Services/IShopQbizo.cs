using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Online shop catalog from Qbizo (db/create_shop_qbizo_import.sql): import items, real photos by barcode, 30-minute price / stock sync.</summary>
    public interface IShopQbizo
    {
        /// <summary>Adds Qbizo items as catalog products (one variant each, linked by pv_qbizo_item); items with a barcode get their real photo when one is found online.</summary>
        Task<List<ShopImportResult>> importFromQbizo(ShopImportRequest request, CancellationToken ct);
        /// <summary>Price, MRP and stock of every linked variant from Qbizo (stock = Qbizo stock − pieces in online orders not shipped yet).</summary>
        Task<DbResult> syncFromQbizo(CancellationToken ct);
        /// <summary>Qbizo item ids already in the catalog.</summary>
        List<long> linkedItems();
        /// <summary>Finds the product's real photo by its barcode and adds it to the product.</summary>
        Task<DbResult> findProductPhoto(int product, CancellationToken ct);
        /// <summary>Product Photos: adds the Qbizo item to the shop (category guessed from its Qbizo category / group / name,
        /// shown online with its own photos) when it is not a shop product yet; null when it already is one.</summary>
        Task<ShopImportResult?> ensureOnShop(long item, int user, CancellationToken ct);
    }
}
