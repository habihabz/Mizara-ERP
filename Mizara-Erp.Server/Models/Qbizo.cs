using System.Text.Json;

namespace Mizara_Erp.Server.Models
{
    /// <summary>Offline ERP (Qbizo) report request: a NAMED report plus typed params (from, to, day ISO dates; months, limit, id numbers).</summary>
    public class QbizoReportRequest
    {
        public string? name { get; set; }
        public Dictionary<string, JsonElement>? @params { get; set; }
    }

    /// <summary>Same shape the desktop bridge returns, so the Angular page works with either source.</summary>
    public class QbizoResult
    {
        public bool ok { get; set; }
        public List<List<Dictionary<string, object?>>>? sets { get; set; }
        public string? code { get; set; }
        public string? message { get; set; }
    }

    /// <summary>Public view of the server's Qbizo connection: never the login or password.</summary>
    public class QbizoStatus
    {
        public bool configured { get; set; }
        public string? server { get; set; }
        public string? database { get; set; }
    }
}
