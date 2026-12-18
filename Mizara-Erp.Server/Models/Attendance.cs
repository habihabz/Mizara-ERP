using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Attendance
    {
        [Key]
        public int a_id { get; set; }
        public int a_employee { get; set; }
        public string? a_employee_code { get; set; }
        public string? a_employee_name { get; set; }
        public int? a_shop { get; set; }
        public string? a_shop_name { get; set; }
        public string? a_pay_type { get; set; }
        public decimal? a_salary { get; set; }
        public DateTime a_date { get; set; }
        public string a_start_time { get; set; } = "";
        public string? a_end_time { get; set; }
        public decimal? a_hours { get; set; }
        public string? a_remarks { get; set; }
        public int a_cre_by { get; set; }
        public string? a_cre_by_name { get; set; }
        public DateTime? a_cre_date { get; set; }
        /// <summary>Y = the staff member started the day from the app.</summary>
        public string? a_self_yn { get; set; }
        /// <summary>Supervisor / GPS / Wi-Fi</summary>
        public string? a_start_method { get; set; }
        public int? a_start_distance_m { get; set; }
        public string? a_end_method { get; set; }
        /// <summary>Y = a time was changed after it was entered; a_orig_* = the times first entered.</summary>
        public string? a_corrected_yn { get; set; }
        public string? a_orig_start { get; set; }
        public string? a_orig_end { get; set; }
        public string? a_upd_by_name { get; set; }
        public DateTime? a_upd_date { get; set; }
    }

    public class AttendanceFilter
    {
        public int employee { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }
}

namespace Mizara_Erp.Server.Models
{
    /// <summary>One row read from the attendance Excel file.</summary>
    public class AttendanceImportLine
    {
        public int row { get; set; }
        public string? code { get; set; }
        public string? date { get; set; }
        public string? start { get; set; }
        public string? end { get; set; }
        public string? shop { get; set; }
        public string? remarks { get; set; }
    }

    public class AttendanceImportInput
    {
        public List<AttendanceImportLine> rows { get; set; } = new();
        /// <summary>false = only check the rows; true = save them when no row has an error.</summary>
        public bool save { get; set; }
        /// <summary>true = replace days already entered; false = skip them.</summary>
        public bool overwrite { get; set; }
    }

    /// <summary>dbo.importAttendance result row. ai_status: New / Update / Skip / Error.</summary>
    public class AttendanceImportResult
    {
        public int ai_row { get; set; }
        public int? ai_employee { get; set; }
        public string? ai_employee_name { get; set; }
        public string? ai_date { get; set; }
        public string? ai_start { get; set; }
        public string? ai_end { get; set; }
        public string? ai_shop_name { get; set; }
        public string? ai_status { get; set; }
        public string? ai_message { get; set; }
    }
}
