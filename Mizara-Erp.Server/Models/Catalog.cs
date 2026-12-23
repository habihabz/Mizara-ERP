using System.Text.Json;

namespace Mizara_Erp.Server.Models
{
    // Product master requests (db/create_products.sql). Rows are returned as dictionaries, so only inputs need classes.

    /// <summary>Save request: <c>item</c> is passed to the SP as JSON unchanged (field names = column names).</summary>
    public class CatalogSaveRequest
    {
        public JsonElement item { get; set; }
        public int user { get; set; }
    }

    public class CatalogIdRequest
    {
        public int id { get; set; }
    }

    public class CatalogListRequest
    {
        public string active_only { get; set; } = "N";
        public int attribute { get; set; }
    }

    public class ProductFilter
    {
        public int category { get; set; }
        public int brand { get; set; }
        public string status { get; set; } = "";      // '' / Active / Inactive / LowStock / NoStock / NoPhoto
        public string online { get; set; } = "";      // '' / Y / N
        public string search { get; set; } = "";
    }

    /// <summary>Catalog > Products > Add from Qbizo: the picked Qbizo items (rows of the "webCatalog" report) with the shop category chosen for each.</summary>
    public class ShopImportRequest
    {
        public List<ShopImportItem> items { get; set; } = new();
        /// <summary>Show online only the items whose real photo was found (others are saved hidden until a photo is added).</summary>
        public bool online_only_with_photo { get; set; } = true;
        public bool featured { get; set; }
        public bool new_arrival { get; set; }
        public int user { get; set; }
    }

    public class ShopImportItem
    {
        public long item_id { get; set; }
        public string? code { get; set; }
        public string? name { get; set; }
        public string? brand { get; set; }
        public string? ean { get; set; }
        public string? hsn { get; set; }
        public decimal? sell_price { get; set; }
        public decimal? mrp { get; set; }
        public decimal? purchase_price { get; set; }
        public decimal? stock { get; set; }
        public int category { get; set; }
    }

    public class ShopImportResult
    {
        public long item_id { get; set; }
        public string? name { get; set; }
        public int id { get; set; }
        public string? message { get; set; }
        /// <summary>Where the photo came from, or null when none was found.</summary>
        public string? photo { get; set; }
        public bool online { get; set; }
    }

    public class StockAdjustRequest
    {
        public int variant { get; set; }
        public decimal qty { get; set; }
        public string type { get; set; } = "Adjustment";
        public string remarks { get; set; } = "";
        public int user { get; set; }
    }

    /// <summary>Everything the product form needs in one call.</summary>
    public class ProductDetail
    {
        public Dictionary<string, object?> product { get; set; } = new();
        public List<Dictionary<string, object?>> variants { get; set; } = new();
        public List<Dictionary<string, object?>> images { get; set; } = new();
        public List<Dictionary<string, object?>> specs { get; set; } = new();
    }
}
