namespace Mizara_Erp.Server.Models
{
    public class ItemPhotoRequest
    {
        public long item { get; set; }
    }

    public class ItemPhotoIdRequest
    {
        public int id { get; set; }
    }

    /// <summary>Form fields sent with the photo files (the Qbizo item they belong to).</summary>
    public class ItemPhotoUpload
    {
        public long item { get; set; }
        public string? code { get; set; }
        public string? name { get; set; }
        public string? barcode { get; set; }
    }

    public class ItemPhotoUploadResult
    {
        public string file_name { get; set; } = "";
        public int id { get; set; }
        public string message { get; set; } = "";
        /// <summary>On the first result: what happened on the online shop ("Added to the online shop", or why not); null when it was already there.</summary>
        public string? shop { get; set; }
    }

    /// <summary>Address of a product image on the web (e.g. the brand's product page: right-click the photo → Copy image address).</summary>
    public class ItemPhotoUrlRequest
    {
        public string? url { get; set; }
    }

    public class ItemPhotoSet
    {
        public List<Dictionary<string, object?>> photos { get; set; } = new();
        public List<Dictionary<string, object?>> shop { get; set; } = new();
    }
}
