using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Product photos of Qbizo items kept in the ERP (ItemPhotos); also added to the linked shop product's images.</summary>
    public interface IItemPhoto
    {
        /// <summary>Every item with a photo: own photos, shop product photos, product id, main file.</summary>
        List<Dictionary<string, object?>> counts();
        /// <summary>1 own photos, 2 shop product images that are not own photos.</summary>
        ItemPhotoSet photos(long item);
        Task<List<ItemPhotoUploadResult>> upload(ItemPhotoUpload input, List<IFormFile> files, string username);
        DbResult delete(int id);
        DbResult setMain(int id);
    }
}
