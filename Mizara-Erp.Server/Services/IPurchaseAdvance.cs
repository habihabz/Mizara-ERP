using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IPurchaseAdvance
    {
        List<PurchaseAdvance> getPurchaseAdvances(PurchaseAdvanceFilter filter);
        PurchaseAdvance getPurchaseAdvance(int id);
        List<PurchaseAdvanceBill> getPurchaseAdvanceBills(int id);
        List<Expense> getPurchaseAdvanceExpenses(int id);
        DbResult createOrUpdatePurchaseAdvance(PurchaseAdvance advance);
        DbResult deletePurchaseAdvance(int id);

        // Recommended ledger entries + posted mark
        List<PurchaseJournalLine> getPurchaseAdvanceJournal(int id);
        DbResult markPurchaseAdvancePosted(PurchasePostRequest request);

        // Supplier bills paid from purchase money in a period (Supplier Payments report, merged with Qbizo by supplier name)
        List<Dictionary<string, object?>> getSupplierAdvancePayments(PurchaseAdvanceFilter filter);

        // Supplier payment entries (dbo.SupplierPayments)
        List<Dictionary<string, object?>> getSupplierPayments(PurchaseAdvanceFilter filter);
        DbResult createOrUpdateSupplierPayment(SupplierPaymentEntry p);
        DbResult deleteSupplierPayment(int id);
        DbResult markSupplierPaymentPosted(SupplierPaymentPostRequest r);

        // Bill copies (stored outside wwwroot; served only through the authorized API)
        Task<BillFileResult> saveBillFile(IFormFile file);
        string? getBillFilePath(string storedName);
    }
}
