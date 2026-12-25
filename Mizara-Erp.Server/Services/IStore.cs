namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Online shop read side (db/create_shop.sql). Only data that is visible online (vw_ShopProducts) — never costs or exact stock.
    /// Each method returns the SP's result sets in order; rows are column -> value (SQL NULL -> null).
    /// </summary>
    public interface IStore
    {
        List<Dictionary<string, object?>> getCategories();
        List<Dictionary<string, object?>> getBrands();
        List<List<Dictionary<string, object?>>> getProducts(StoreQuery q);
        List<List<Dictionary<string, object?>>> getProduct(string slug);
        List<List<Dictionary<string, object?>>> suggest(string q);
        List<Dictionary<string, object?>> getCart(IEnumerable<int> variants);
        List<Dictionary<string, object?>> getSitemap();
    }

    public class StoreQuery
    {
        public string? category { get; set; }
        public string? q { get; set; }
        public string? brands { get; set; }
        public string? values { get; set; }
        public decimal? min { get; set; }
        public decimal? max { get; set; }
        public string? stock { get; set; }     // "1" = in stock only
        public string? flag { get; set; }      // featured / new / sale / tarnish (anti-tarnish jewellery)
        public string? sort { get; set; }      // new / price_asc / price_desc / name
        public int page { get; set; } = 1;
        public int size { get; set; } = 24;
    }
}
