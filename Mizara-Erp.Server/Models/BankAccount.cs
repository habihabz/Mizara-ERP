using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class BankAccount
    {
        [Key]
        public int ba_id { get; set; }
        public string? ba_name { get; set; }
        public string? ba_bank_name { get; set; }
        public string? ba_account_no { get; set; }
        public string? ba_ifsc { get; set; }
        public string? ba_branch { get; set; }
        public string? ba_type { get; set; }
        public decimal ba_opening_balance { get; set; }
        public int? ba_shop { get; set; }
        public string? ba_shop_name { get; set; }
        public string? ba_remarks { get; set; }
        public string? ba_active_yn { get; set; }
        public decimal ba_ledger_balance { get; set; }
        public decimal ba_current_balance { get; set; }
        public DateTime? ba_balance_date { get; set; }
        public decimal ba_total_savings { get; set; }
        public int? ba_cre_by { get; set; }
        public string? ba_cre_by_name { get; set; }
        public DateTime? ba_cre_date { get; set; }
    }

    public class BankLedger
    {
        [Key]
        public long bl_row { get; set; }
        public DateTime? bl_date { get; set; }
        public string? bl_type { get; set; }
        public string? bl_description { get; set; }
        public string? bl_shop { get; set; }
        public string? bl_reference { get; set; }
        public decimal? bl_debit { get; set; }
        public decimal? bl_credit { get; set; }
        public decimal bl_balance { get; set; }
        public decimal? bl_entered_balance { get; set; }
        public decimal? bl_difference { get; set; }
    }

    public class BankLedgerFilter
    {
        public int account { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }
}
