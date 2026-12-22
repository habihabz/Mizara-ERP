namespace Mizara_Erp.Server.Models
{
    /// <summary>Phone location sent when a staff member starts / ends their own day.</summary>
    public class SelfAttendanceInput
    {
        public decimal? lat { get; set; }
        public decimal? lng { get; set; }
        /// <summary>GPS accuracy in metres.</summary>
        public int? accuracy { get; set; }
        /// <summary>Shop chosen when starting (0 / null = home shop).</summary>
        public int? shop { get; set; }
    }

    public class AttendanceBoardFilter
    {
        /// <summary>Day to show; null = today (India time).</summary>
        public DateTime? date { get; set; }
        public int shop { get; set; }
    }

    public class MyStaffHomeFilter
    {
        /// <summary>yyyy-MM; blank = current month.</summary>
        public string? month { get; set; }
    }

    public class SalaryReleaseInput
    {
        public int employee { get; set; }
        /// <summary>yyyy-MM</summary>
        public string? month { get; set; }
        public string? paid_mode { get; set; } = "Cash";
        public int? account { get; set; }
        public DateTime? paid_date { get; set; }
        public string? remarks { get; set; }
    }

    public class ShopLocation
    {
        public int s_id { get; set; }
        public string? s_name { get; set; }
        public string? s_active_yn { get; set; }
        public decimal? s_latitude { get; set; }
        public decimal? s_longitude { get; set; }
        public int s_geofence_m { get; set; } = 100;
        public string? s_wifi_ips { get; set; }
        public int s_staff_count { get; set; }
    }
}
