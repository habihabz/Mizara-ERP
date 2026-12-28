namespace Mizara_Erp.Server.Models
{
    /// <summary>A payment to a supplier (dbo.SupplierPayments); supplier = Qbizo Accounts Payable account + name.</summary>
    public class SupplierPaymentEntry
    {
        public int spm_id { get; set; }
        public DateTime? spm_date { get; set; }
        public int spm_shop { get; set; }
        public long? spm_supplier_id { get; set; }
        public string? spm_supplier_name { get; set; }
        public decimal spm_amount { get; set; }
        public string? spm_payment_mode { get; set; }
        public int? spm_account { get; set; }
        public string? spm_reference { get; set; }
        public string? spm_remarks { get; set; }
        public int user { get; set; }
    }

    public class SupplierPaymentPostRequest
    {
        public int id { get; set; }
        public string? posted { get; set; }
        public string? voucher_no { get; set; }
        public int user { get; set; }
    }
}
