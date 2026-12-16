using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class PayrollReport
    {
        [Key]
        public int p_employee { get; set; }
        public string? p_employee_code { get; set; }
        public string? p_employee_name { get; set; }
        public int? p_shop { get; set; }
        public string? p_shop_name { get; set; }
        public string? p_pay_type { get; set; }
        public decimal? p_rate { get; set; }
        public int p_days_worked { get; set; }
        public decimal p_total_hours { get; set; }
        public decimal p_payable { get; set; }
    }

    public class PayrollFilter
    {
        public int employee { get; set; }
        public int shop { get; set; }
        public string pay_type { get; set; } = "";
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }
}
