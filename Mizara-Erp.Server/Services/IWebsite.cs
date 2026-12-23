using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Shop website content (settings, slides, collections, products, enquiries, images).</summary>
    public interface IWebsite
    {
        List<WebSetting> getWebSettings();
        DbResult saveWebSettings(WebSettingsSaveRequest request);

        List<WebSlide> getWebSlides(bool activeOnly);
        DbResult createOrUpdateWebSlide(WebSlide slide, int user);
        DbResult deleteWebSlide(int id);

        List<WebCollection> getWebCollections(bool activeOnly);
        DbResult createOrUpdateWebCollection(WebCollection collection, int user);
        DbResult deleteWebCollection(int id);

        List<WebProduct> getWebProducts(int collection, bool activeOnly, bool featuredOnly = false, string collectionSlug = "");
        DbResult createOrUpdateWebProduct(WebProduct product, int user);
        DbResult deleteWebProduct(int id);
        /// <summary>Copy selling price, MRP and stock from Qbizo to every product linked to a Qbizo item.</summary>
        Task<DbResult> syncWebProductsFromQbizo(CancellationToken ct);
        /// <summary>Adds Qbizo items as website products; branded items with a barcode get their real photo when one is found online.</summary>
        Task<List<WebImportResult>> importWebProductsFromQbizo(WebImportRequest request, CancellationToken ct);
        /// <summary>Looks up the real photo of a product by its barcode and sets it (keeps the current photo when none is found).</summary>
        Task<DbResult> findWebProductPhoto(int id, CancellationToken ct);

        List<WebEnquiry> getWebEnquiries(WebEnquiryFilter filter);
        DbResult createWebEnquiry(WebEnquiryForm form, string ip);
        DbResult updateWebEnquiry(WebEnquiryUpdate request);
        DbResult deleteWebEnquiry(int id);

        WebSiteData getSiteData();

        Task<WebImageResult> saveWebImage(IFormFile file);
        string? getWebImagePath(string fileName);
    }
}
