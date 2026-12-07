namespace Mizara_Erp.Server.Models
{
    /// <summary>
    /// Shared filter object for every report SP. Mirror any new field in
    /// mizara-erp.client/src/app/models/report.parms.model.ts and add it as an SP parameter
    /// with the same name (@rp_xxx) and a safe default.
    /// </summary>
    public class ReportParms
    {
        public string? rp_date_range { get; set; } = string.Empty;   // 'yyyy-MM-dd,yyyy-MM-dd'
        public string? rp_report_type { get; set; } = string.Empty;
        public string? rp_flag { get; set; } = string.Empty;
        public int? rp_user { get; set; } = 0;
        public int? rp_shop { get; set; } = 0;
        public int? rp_category { get; set; } = 0;
        public int? rp_make { get; set; } = 0;                        // brand (Make table)
        public int? rp_supplier { get; set; } = 0;
        public int? rp_customer { get; set; } = 0;
        public string? rp_sku { get; set; } = string.Empty;
        public string? rp_invoice_no { get; set; } = string.Empty;
        public string? rp_year { get; set; } = string.Empty;
        public string? rp_month { get; set; } = string.Empty;
        public string? rp_active_only { get; set; } = "Y";
    }
}
