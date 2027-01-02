using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Mizara_Erp.Server.Models
{
    // Purchase money: cash / bank taken to buy stock, settled with the purchase amount and any balance returned.
    public class PurchaseAdvance
    {
        [Key]
        public int pa_id { get; set; }
        public DateTime? pa_date { get; set; }
        public int pa_shop { get; set; }
        public string? pa_shop_name { get; set; }
        public string? pa_person { get; set; }
        public string? pa_purpose { get; set; }
        public int? pa_supplier { get; set; }
        public string? pa_supplier_name { get; set; }
        public decimal pa_cash_taken { get; set; }
        public decimal pa_bank_taken { get; set; }
        public int? pa_bank_account { get; set; }
        public string? pa_bank_account_name { get; set; }
        public string? pa_bank_reference { get; set; }
        public string? pa_status { get; set; }
        public DateTime? pa_settle_date { get; set; }
        public decimal? pa_purchase_amount { get; set; }
        public string? pa_bill_no { get; set; }
        public decimal pa_cash_returned { get; set; }
        public decimal pa_bank_returned { get; set; }
        public int? pa_return_account { get; set; }
        public string? pa_return_account_name { get; set; }
        public int? pa_pot { get; set; }          // money book pot the cash was taken from (NULL = cash box)
        public int? pa_return_pot { get; set; }   // pot the cash balance went back to (NULL = the same pot)
        public string? pa_extra_pots { get; set; }   // extra cash from other pots: JSON [{p: pot, a: amount}], part of pa_cash_taken
        public string? pa_take_denoms { get; set; }   // notes taken out of the main pot: JSON [{t, d, c}] (null = keep)
        public string? pa_return_denoms { get; set; } // notes put back in the return pot at settle: JSON [{t, d, c}] (null = keep)
        public decimal pa_total_taken { get; set; }
        public decimal pa_total_returned { get; set; }
        public decimal pa_outstanding { get; set; }
        public int pa_bill_count { get; set; }
        public decimal pa_bills_amount { get; set; }
        public decimal pa_bills_paid { get; set; }
        public decimal pa_expense_total { get; set; }
        public decimal pa_spent { get; set; }
        public decimal pa_balance { get; set; }
        public string? pa_bill_suppliers { get; set; }
        public string? pa_posted_yn { get; set; }
        public string? pa_voucher_no { get; set; }
        public DateTime? pa_posted_date { get; set; }
        public int? pa_posted_by { get; set; }
        public string? pa_remarks { get; set; }
        public int? pa_cre_by { get; set; }
        public string? pa_cre_by_name { get; set; }
        public DateTime? pa_cre_date { get; set; }
        public int? pa_upd_by { get; set; }
        public DateTime? pa_upd_date { get; set; }

        // Input only: 'Y' = settle (purchase done), 'N' = money still out
        [NotMapped]
        public string? settle { get; set; }

        // Input only: the full list of bills / trip expenses (saved rows keep their id)
        [NotMapped]
        public List<PurchaseAdvanceBill>? bills { get; set; }
        [NotMapped]
        public List<Expense>? expenses { get; set; }
    }

    public class PurchaseAdvanceBill
    {
        [Key]
        public int pab_id { get; set; }
        public int pab_advance { get; set; }
        public DateTime? pab_date { get; set; }
        public int? pab_supplier { get; set; }
        public string? pab_supplier_name { get; set; }
        public string? pab_bill_no { get; set; }
        public decimal pab_bill_amount { get; set; }
        public decimal pab_paid_amount { get; set; }
        public string? pab_details { get; set; }
        public string? pab_file_path { get; set; }
        public string? pab_file_name { get; set; }
        public int? pab_cre_by { get; set; }
        public DateTime? pab_cre_date { get; set; }
        public int? pab_upd_by { get; set; }
        public DateTime? pab_upd_date { get; set; }
    }

    public class BillFileResult
    {
        public string? file_path { get; set; }
        public string? file_name { get; set; }
        public string? message { get; set; }
    }

    // One line of a recommended ledger voucher (dbo.getPurchaseAdvanceJournal)
    public class PurchaseJournalLine
    {
        [Key]
        public long je_row { get; set; }
        public string? je_view { get; set; }          // Consolidated / Detailed
        public int je_voucher { get; set; }
        public DateTime? je_date { get; set; }
        public string? je_voucher_type { get; set; }  // Journal / Payment / Purchase / Receipt
        public long je_line { get; set; }
        public string? je_account { get; set; }
        public string? je_group { get; set; }
        public decimal? je_debit { get; set; }
        public decimal? je_credit { get; set; }
        public string? je_narration { get; set; }
    }

    public class PurchasePostRequest
    {
        public int id { get; set; }
        public string? posted { get; set; }           // Y = mark posted, N = unmark
        public string? voucher_no { get; set; }
        public DateTime? posted_date { get; set; }
        public int user { get; set; }
    }

    public class BillFileRequest
    {
        public string? file_path { get; set; }
    }

    public class PurchaseAdvanceFilter
    {
        public int shop { get; set; }
        public string? status { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }
}
