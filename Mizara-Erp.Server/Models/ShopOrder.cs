namespace Mizara_Erp.Server.Models
{
    public class ShopOrderFilter
    {
        public string? status { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
        public string? search { get; set; }
        public string? payment { get; set; }
    }

    public class ShopOrderIdRequest { public int id { get; set; } public int user { get; set; } }

    public class ShopOrderStatusRequest
    {
        public int id { get; set; }
        public string? status { get; set; }
        public string? note { get; set; }
        public int user { get; set; }
    }

    public class ShopOrderNoteRequest
    {
        public int id { get; set; }
        public string? note { get; set; }
        public string? reason { get; set; }
        public bool is_public { get; set; }
        public int user { get; set; }
    }

    public class ShopOrderPackageRequest
    {
        public int id { get; set; }
        public int weight { get; set; }
        public decimal? length { get; set; }
        public decimal? width { get; set; }
        public decimal? height { get; set; }
        public int user { get; set; }
    }

    public class ShopPickupRequest
    {
        public DateTime date { get; set; }
        public string? time { get; set; }
        public int count { get; set; }
    }
}
