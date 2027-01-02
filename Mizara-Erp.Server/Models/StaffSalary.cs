using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    /// <summary>Money given to staff before pay day; deducted from the salary of sa_month.</summary>
    public class SalaryAdvance
    {
        [Key]
        public int sa_id { get; set; }
        public int sa_employee { get; set; }
        public string? sa_employee_code { get; set; }
        public string? sa_employee_name { get; set; }
        public DateTime sa_date { get; set; }
        public DateTime? sa_month { get; set; }
        public decimal sa_amount { get; set; }
        public string sa_payment_mode { get; set; } = "Cash";
        public int? sa_account { get; set; }
        public string? sa_account_name { get; set; }
        public string? sa_remarks { get; set; }
        public int sa_cre_by { get; set; }
        public string? sa_cre_by_name { get; set; }
        public DateTime? sa_cre_date { get; set; }
        /// <summary>Cash: money book pot it was paid from (null = cash box).</summary>
        public int? sa_pot { get; set; }
        public string? sa_pot_name { get; set; }
        /// <summary>Notes handed over, JSON [{t, d, c}]; total = sa_amount.</summary>
        public string? sa_denoms { get; set; }
    }

    /// <summary>Goods a staff member bought in the shop, linked to the Qbizo till bill; deducted from the salary of stp_month.</summary>
    public class StaffPurchase
    {
        [Key]
        public int stp_id { get; set; }
        public int stp_employee { get; set; }
        public string? stp_employee_code { get; set; }
        public string? stp_employee_name { get; set; }
        public DateTime stp_date { get; set; }
        public DateTime? stp_month { get; set; }
        public string? stp_bill_no { get; set; }
        public long? stp_bill_id { get; set; }
        public decimal stp_amount { get; set; }
        public string? stp_remarks { get; set; }
        public int stp_cre_by { get; set; }
        public string? stp_cre_by_name { get; set; }
        public DateTime? stp_cre_date { get; set; }
    }

    /// <summary>Incentive or bonus added to the salary of sad_month and paid with it.</summary>
    public class SalaryAddition
    {
        [Key]
        public int sad_id { get; set; }
        public int sad_employee { get; set; }
        public string? sad_employee_code { get; set; }
        public string? sad_employee_name { get; set; }
        /// <summary>Incentive / Bonus</summary>
        public string sad_type { get; set; } = "Incentive";
        public DateTime sad_date { get; set; }
        public DateTime? sad_month { get; set; }
        public decimal sad_amount { get; set; }
        public string? sad_remarks { get; set; }
        public int sad_cre_by { get; set; }
        public string? sad_cre_by_name { get; set; }
        public DateTime? sad_cre_date { get; set; }
    }

    /// <summary>getSalarySheet row: gross by pay type + incentives + bonus - advances - staff purchases = net.</summary>
    public class SalarySheetRow
    {
        [Key]
        public int ss_employee { get; set; }
        public string? ss_employee_code { get; set; }
        public string? ss_employee_name { get; set; }
        public string? ss_designation { get; set; }
        public int? ss_shop { get; set; }
        public string? ss_shop_name { get; set; }
        public string? ss_pay_type { get; set; }
        public decimal ss_rate { get; set; }
        public string? ss_month { get; set; }
        public int ss_days { get; set; }
        public decimal ss_hours { get; set; }
        public int ss_open_days { get; set; }
        public decimal ss_gross { get; set; }
        public decimal ss_advances { get; set; }
        public int ss_advance_count { get; set; }
        public decimal ss_purchases { get; set; }
        public int ss_purchase_count { get; set; }
        public decimal ss_incentives { get; set; }
        public decimal ss_bonus { get; set; }
        public int ss_addition_count { get; set; }
        public decimal ss_net { get; set; }
        /// <summary>SalaryReleases.sr_id when the month is released (figures are then the frozen payslip).</summary>
        public int? ss_release_id { get; set; }
        public string? ss_paid_date { get; set; }
        public string? ss_paid_mode { get; set; }
        /// <summary>Money book pot or bank account it was paid from.</summary>
        public string? ss_paid_from { get; set; }
        /// <summary>Notes handed over, JSON [{t, d, c}].</summary>
        public string? ss_paid_denoms { get; set; }
    }

    public class StaffSalaryFilter
    {
        public int employee { get; set; }
        public int shop { get; set; }
        /// <summary>yyyy-MM; blank = all months (lists) or the current month (salary sheet).</summary>
        public string? month { get; set; }
        /// <summary>Incentives & bonus list: Incentive / Bonus; blank = both.</summary>
        public string? type { get; set; }
    }
}
