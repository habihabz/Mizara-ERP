using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Product photos of Qbizo items kept in the ERP (ItemPhotos); also added to the linked shop product's images.</summary>
    public interface IItemPhoto
    {
        /// <summary>Deletes a photo of the item's shop product (ProductImages pi_id) and its file when nothing else uses it.</summary>
        DbResult deleteShopPhoto(int id);
        /// <summary>Downloads an image from a public http(s) address (no private / local addresses, 8 MB, JPG / PNG / WEBP / GIF);
        /// the page aligns it and sends it to uploadItemPhotos. Null bytes with a message when it cannot be used.</summary>
        Task<(byte[]? bytes, string type, string message)> fetchImage(string? url, CancellationToken ct);
        /// <summary>Every item with a photo: own photos, shop product photos, product id, main file.</summary>
        List<Dictionary<string, object?>> counts();
        /// <summary>1 own photos, 2 shop product images that are not own photos.</summary>
        ItemPhotoSet photos(long item);
        Task<List<ItemPhotoUploadResult>> upload(ItemPhotoUpload input, List<IFormFile> files, string username);
        DbResult delete(int id);
        DbResult setMain(int id);
    }
}
