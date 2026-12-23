using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    // Shop website content (db/create_website.sql). Write SPs receive the object as JSON.

    public class WebSetting
    {
        [Key]
        public string ws_key { get; set; } = "";
        public string? ws_value { get; set; }
        public string? ws_label { get; set; }
        public string? ws_group { get; set; }
        public string? ws_type { get; set; }
        public string? ws_hint { get; set; }
        public int ws_sort { get; set; }
        public DateTime? ws_upd_date { get; set; }
    }

    public class WebSlide
    {
        [Key]
        public int sl_id { get; set; }
        public string? sl_eyebrow { get; set; }
        public string? sl_title { get; set; }
        public string? sl_subtitle { get; set; }
        public string? sl_button_text { get; set; }
        public string? sl_button_link { get; set; }
        public string? sl_image { get; set; }
        public int sl_sort { get; set; }
        public string? sl_active_yn { get; set; }
        public int? sl_cre_by { get; set; }
        public DateTime? sl_cre_date { get; set; }
    }

    public class WebCollection
    {
        [Key]
        public int wc_id { get; set; }
        public string? wc_name { get; set; }
        public string? wc_slug { get; set; }
        public string? wc_description { get; set; }
        public string? wc_icon { get; set; }
        public string? wc_image { get; set; }
        public int wc_sort { get; set; }
        public string? wc_active_yn { get; set; }
        public int? wc_cre_by { get; set; }
        public DateTime? wc_cre_date { get; set; }
        public int wc_product_count { get; set; }
    }

    public class WebProduct
    {
        [Key]
        public int wp_id { get; set; }
        public int? wp_collection { get; set; }
        public string? wp_name { get; set; }
        public string? wp_description { get; set; }
        public decimal? wp_price { get; set; }
        public decimal? wp_old_price { get; set; }
        public string? wp_badge { get; set; }
        public string? wp_image { get; set; }
        public string? wp_featured_yn { get; set; }
        public int wp_sort { get; set; }
        public string? wp_active_yn { get; set; }
        public int? wp_cre_by { get; set; }
        public DateTime? wp_cre_date { get; set; }
        public string? wp_collection_name { get; set; }
        public string? wp_collection_slug { get; set; }
        /// <summary>Units in stock shown on the site (NULL = not shown).</summary>
        public int? wp_stock { get; set; }
        /// <summary>JSON list of colour options: [{"name":"Gold","hex":"#C9A227","image":"file or empty"}].</summary>
        public string? wp_colors { get; set; }
        /// <summary>Qbizo ItemMaster.ItemID: price, MRP and stock are copied from it.</summary>
        public long? wp_qbizo_item { get; set; }
        public DateTime? wp_synced { get; set; }
        public string? wp_brand { get; set; }
        /// <summary>EAN used to find the real product photo online.</summary>
        public string? wp_barcode { get; set; }
        /// <summary>Credit shown with a photo taken from an open product database (NULL for own photos).</summary>
        public string? wp_image_credit { get; set; }
    }

    public class WebEnquiry
    {
        [Key]
        public int we_id { get; set; }
        public string? we_name { get; set; }
        public string? we_phone { get; set; }
        public string? we_email { get; set; }
        public string? we_subject { get; set; }
        public string? we_message { get; set; }
        public int? we_product { get; set; }
        public string? we_status { get; set; }
        public string? we_notes { get; set; }
        public string? we_ip { get; set; }
        public DateTime? we_cre_date { get; set; }
        public int? we_upd_by { get; set; }
        public DateTime? we_upd_date { get; set; }
        public string? we_product_name { get; set; }
        public string? we_upd_by_name { get; set; }
    }

    // ── Requests ──
    public class WebSaveRequest<T>
    {
        public T? item { get; set; }
        public int user { get; set; }
    }

    public class WebSettingsSaveRequest
    {
        public List<WebSetting> settings { get; set; } = new();
        public int user { get; set; }
    }

    public class WebProductFilter
    {
        public int collection { get; set; }
        public string active_only { get; set; } = "N";
    }

    public class WebEnquiryFilter
    {
        public string status { get; set; } = "";
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }

    public class WebEnquiryUpdate
    {
        public int id { get; set; }
        public string status { get; set; } = "New";
        public string? notes { get; set; }
        public int user { get; set; }
    }

    public class WebIdRequest
    {
        public int id { get; set; }
    }

    /// <summary>Website Products > Add from Qbizo: the chosen Qbizo items (rows of the webCatalog report) and their collections.</summary>
    public class WebImportRequest
    {
        public List<WebImportItem> items { get; set; } = new();
        public bool featured { get; set; }
        public int user { get; set; }
    }

    public class WebImportItem
    {
        public long item_id { get; set; }
        public string? name { get; set; }
        public string? brand { get; set; }
        public string? ean { get; set; }
        public decimal? sell_price { get; set; }
        public decimal? mrp { get; set; }
        public decimal? stock { get; set; }
        public int collection { get; set; }
    }

    public class WebImportResult
    {
        public long item_id { get; set; }
        public string? name { get; set; }
        public int id { get; set; }
        public string? message { get; set; }
        /// <summary>Where the photo came from, or null when none was found.</summary>
        public string? photo { get; set; }
    }

    /// <summary>Public contact form. <c>website</c> is a hidden honeypot field: real visitors leave it empty.</summary>
    public class WebEnquiryForm
    {
        [Required, StringLength(100)] public string we_name { get; set; } = "";
        [StringLength(30)] public string? we_phone { get; set; }
        [StringLength(150)] public string? we_email { get; set; }
        [StringLength(150)] public string? we_subject { get; set; }
        [Required, StringLength(2000)] public string we_message { get; set; } = "";
        public int? we_product { get; set; }
        public string? website { get; set; }
    }

    public class WebImageResult
    {
        public string file_name { get; set; } = "";
        public string message { get; set; } = "";
    }

    /// <summary>Everything the website's pages need in one call.</summary>
    public class WebSiteData
    {
        public Dictionary<string, string> settings { get; set; } = new();
        public List<WebSlide> slides { get; set; } = new();
        public List<WebCollection> collections { get; set; } = new();
        public List<WebProduct> featured { get; set; } = new();
    }
}
