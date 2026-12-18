using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Expense
    {
        [Key]
        public int ex_id { get; set; }
        public DateTime? ex_date { get; set; }
        public int ex_shop { get; set; }
        public string? ex_shop_name { get; set; }
        public int? ex_category { get; set; }
        public string? ex_category_name { get; set; }
        public string? ex_description { get; set; }
        public string? ex_paid_to { get; set; }
        public decimal ex_amount { get; set; }
        public string? ex_payment_mode { get; set; }
        public int? ex_account { get; set; }
        public string? ex_account_name { get; set; }
        public string? ex_reference { get; set; }
        public string? ex_remarks { get; set; }
        public int? ex_purchase_advance { get; set; }   // set when paid out of purchase money (ex_payment_mode 'Purchase')
        public int? ex_pot { get; set; }                // MoneyPots.mp_id when a cash expense is paid from another pot (petty cash, owner, ...)
        public int? ex_cre_by { get; set; }
        public string? ex_cre_by_name { get; set; }
        public DateTime? ex_cre_date { get; set; }
        public int? ex_upd_by { get; set; }
        public DateTime? ex_upd_date { get; set; }
    }

    public class ExpenseFilter
    {
        public int shop { get; set; }
        public int category { get; set; }
        public string? payment_mode { get; set; }
        public int account { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }
}
