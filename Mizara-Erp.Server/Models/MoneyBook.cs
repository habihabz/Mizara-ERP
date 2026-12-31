namespace Mizara_Erp.Server.Models
{
    /// <summary>Money book filter: shop, pot (0 = all) and period; month ("yyyy-MM") for the journal.</summary>
    public class MoneyBookFilter
    {
        public int shop { get; set; }
        public int pot { get; set; }
        public DateTime? from_date { get; set; }
        public DateTime? to_date { get; set; }
        public string? month { get; set; }
        public bool all { get; set; }   // getMoneyPots: include switched-off pots
    }

    public class MoneyPotInput
    {
        public int mp_id { get; set; }
        public string? mp_name { get; set; }
        public decimal mp_opening_balance { get; set; }
        public DateTime? mp_opening_date { get; set; }
        public string? mp_active_yn { get; set; }
        public string? mp_ledger { get; set; }
        public string? mp_opening_denoms { get; set; }   // JSON [{t,d,c}] notes counted (cash pots)
    }

    public class MoneyEntryInput
    {
        public int me_id { get; set; }
        public int me_shop { get; set; }
        public DateTime? me_date { get; set; }
        public string? me_kind { get; set; }
        public int? me_from_pot { get; set; }
        public int? me_to_pot { get; set; }
        public decimal me_amount { get; set; }
        public string? me_remarks { get; set; }
        public string? me_denoms { get; set; }   // JSON [{t,d,c}] notes counted; amount = their total
        public string? me_to_denoms { get; set; }   // transfer that changes notes: notes put into the to pot
    }

    /// <summary>Two result sets as rows of column → value.</summary>
    public class MoneyBookResult
    {
        public List<Dictionary<string, object?>> pots { get; set; } = new();
        public List<Dictionary<string, object?>> rows { get; set; } = new();
    }
}
