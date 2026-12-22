using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Shop
    {
        [Key]
        public int s_id { get; set; }
        public string? s_name { get; set; } = string.Empty;
        public string? s_active_yn { get; set; } = "Y";

        // legal / registration
        public string? s_code { get; set; }
        public string? s_legal_name { get; set; }
        public string? s_owner_name { get; set; }
        public string? s_gst_no { get; set; }
        public string? s_pan_no { get; set; }
        public string? s_licence_no { get; set; }
        public DateTime? s_licence_expiry { get; set; }
        public string? s_shop_est_no { get; set; }
        public DateTime? s_shop_est_expiry { get; set; }

        // address & contact
        public string? s_address { get; set; }
        public string? s_city { get; set; }
        public string? s_state { get; set; }
        public string? s_pincode { get; set; }
        public string? s_country { get; set; }
        public string? s_phone { get; set; }
        public string? s_email { get; set; }

        // defaults (new staff, bills, payments)
        public string? s_country_code { get; set; }
        public string? s_nationality { get; set; }
        public string? s_currency { get; set; }
        public int? s_bank_account { get; set; }
        public string? s_bank_account_name { get; set; }
        public string? s_bill_footer { get; set; }

        /// <summary>Documents attached; documents / registrations expired or expiring within 30 days.</summary>
        public int s_doc_count { get; set; }
        public int s_doc_alerts { get; set; }

        public int? s_cre_by { get; set; }
        public string? s_cre_by_name { get; set; } = string.Empty;
        public DateTime s_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;
    }

    /// <summary>A legal document attached to a shop (ShopDocuments). sd_status: Expired / Expiring / Valid / No expiry.</summary>
    public class ShopDocument
    {
        [Key]
        public int sd_id { get; set; }
        public int sd_shop { get; set; }
        public string? sd_shop_name { get; set; }
        public string? sd_type { get; set; }
        public string? sd_number { get; set; }
        public DateTime? sd_issue_date { get; set; }
        public DateTime? sd_expiry_date { get; set; }
        public string? sd_file_path { get; set; }
        public string? sd_file_name { get; set; }
        public string? sd_remarks { get; set; }
        public int? sd_days_left { get; set; }
        public string? sd_status { get; set; }
        public int sd_cre_by { get; set; }
        public string? sd_cre_by_name { get; set; }
        public DateTime? sd_cre_date { get; set; }
        public string? sd_upd_by_name { get; set; }
        public DateTime? sd_upd_date { get; set; }
    }

    public class ShopDocumentFilter { public int shop { get; set; } }

    public class ShopFileResult
    {
        public string? file_path { get; set; }
        public string? file_name { get; set; }
        public string message { get; set; } = "";
    }
}
