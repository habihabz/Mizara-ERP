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
        /// <summary>Cash: money book pot it is paid from (null = cash box of the staff member's shop).</summary>
        public int? pot { get; set; }
        /// <summary>Notes handed over, JSON [{t, d, c}] (cash pots).</summary>
        public string? denoms { get; set; }
        /// <summary>Money actually paid (null = the net); anything above the net is added as extra_type.</summary>
        public decimal? amount { get; set; }
        /// <summary>Incentive or Bonus: what the money above the net is added as.</summary>
        public string? extra_type { get; set; }
        /// <summary>The net the user saw; refused when it has changed since.</summary>
        public decimal? net { get; set; }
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
