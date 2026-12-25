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
    }

    public class ItemPhotoSet
    {
        public List<Dictionary<string, object?>> photos { get; set; } = new();
        public List<Dictionary<string, object?>> shop { get; set; } = new();
    }
}
