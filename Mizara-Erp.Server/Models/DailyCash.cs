using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Mizara_Erp.Server.Models
{
    public class DailyCash
    {
        [Key]
        public int dc_id { get; set; }
        public int dc_shop { get; set; }
        public string? dc_shop_name { get; set; }
        public DateTime? dc_date { get; set; }
        public string? dc_status { get; set; }
        public string? dc_opening_denoms { get; set; }
        public decimal dc_opening_cash { get; set; }
        public string? dc_closing_denoms { get; set; }
        public decimal? dc_closing_cash { get; set; }
        public decimal dc_erp_cash { get; set; }
        public decimal dc_erp_bank { get; set; }
        public int? dc_collection_account { get; set; }
        public string? dc_collection_account_name { get; set; }
        public decimal dc_expenses { get; set; }
        public decimal dc_bank_expenses { get; set; }
        public decimal dc_purchase_cash { get; set; }   // purchase money: cash taken - cash returned that day
        public decimal dc_purchase_bank { get; set; }   // purchase money: bank taken - bank returned that day
        public decimal dc_other_cash { get; set; }      // money book: salary paid, transfers, owner money in / out of the cash box that day
        public decimal dc_other_bank { get; set; }      // money book: same for the tracked bank accounts
        public decimal dc_bank_deposit { get; set; }
        public int? dc_deposit_account { get; set; }
        public string? dc_deposit_account_name { get; set; }
        public decimal dc_savings { get; set; }
        public string? dc_savings_source { get; set; }
        public int? dc_savings_account { get; set; }
        public string? dc_savings_account_name { get; set; }
        public decimal dc_savings_target { get; set; }
        public decimal dc_bank_opening { get; set; }
        public decimal? dc_bank_closing { get; set; }
        public decimal? dc_expected_cash { get; set; }
        public decimal? dc_cash_difference { get; set; }
        public decimal? dc_opening_difference { get; set; }   // counted at day open − money book cash box balance (money book)
        public string? dc_savings_denoms { get; set; }        // notes moved to the savings box at close (JSON [{t,d,c}])
        public string? dc_deposit_denoms { get; set; }        // notes deposited to the bank at close
        public decimal? dc_expected_bank { get; set; }
        public decimal? dc_bank_difference { get; set; }
        public string? dc_remarks { get; set; }
        public int? dc_cre_by { get; set; }
        public string? dc_cre_by_name { get; set; }
        public DateTime? dc_cre_date { get; set; }
        public int? dc_upd_by { get; set; }
        public DateTime? dc_upd_date { get; set; }
        public int? dc_closed_by { get; set; }
        public string? dc_closed_by_name { get; set; }
        public DateTime? dc_closed_date { get; set; }

        // Save-only fields (not returned by the get procedures)
        [NotMapped] public List<DailyCashBank>? dc_banks { get; set; }
        [NotMapped] public string? dc_close_day { get; set; }
    }

    public class DailyCashBank
    {
        [Key]
        public int dcb_account { get; set; }
        public string? dcb_account_name { get; set; }
        public string? dcb_bank_name { get; set; }
        public string? dcb_account_type { get; set; }
        public decimal dcb_opening_balance { get; set; }
        public decimal? dcb_closing_balance { get; set; }
    }

    public class DailyCashFilter
    {
        public int shop { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
    }

    public class CollectionAccountInput
    {
        public int shop { get; set; }
        public int account { get; set; }
    }

    public class DailyCashKey
    {
        public int id { get; set; }
        public int shop { get; set; }
        public DateTime? date { get; set; }
    }
}
