namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// The ERP clock: India time (IST, UTC+5:30), the same as dbo.GetIndiaTime() / dbo.GetGulfTime() in the database.
    /// Use it instead of DateTime.Now / DateTime.Today, which follow the server's own time zone (UTC on the VPS).
    /// </summary>
    public static class IndiaTime
    {
        public static readonly TimeSpan Offset = TimeSpan.FromMinutes(330);
        public static DateTime Now => DateTime.UtcNow.Add(Offset);
        public static DateTime Today => Now.Date;
    }
}
