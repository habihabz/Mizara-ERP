namespace Mizara_Erp.Server.Models
{
    /// <summary>Generic request body for list/lookup endpoints.</summary>
    public class RequestParams
    {
        public int id { get; set; }
        public string sku { get; set; } = string.Empty;
        public string name { get; set; } = string.Empty;
        public string type { get; set; } = string.Empty;
        public string details { get; set; } = string.Empty;
        public int user { get; set; }
        public int orderno { get; set; }
        public int shop { get; set; }
        public int category { get; set; }
        public string dateRange { get; set; } = string.Empty;
        public string flag { get; set; } = string.Empty;
        public int make { get; set; }
        public int status { get; set; }
        public string remarks { get; set; } = string.Empty;
        public int ref_id { get; set; }
    }
}
