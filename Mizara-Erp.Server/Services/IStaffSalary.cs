using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IStaffSalary
    {
        List<SalarySheetRow> getSalarySheet(StaffSalaryFilter filter);
        List<SalaryAdvance> getSalaryAdvances(StaffSalaryFilter filter);
        DbResult createOrUpdateSalaryAdvance(SalaryAdvance advance);
        DbResult deleteSalaryAdvance(int id);
        List<StaffPurchase> getStaffPurchases(StaffSalaryFilter filter);
        DbResult createOrUpdateStaffPurchase(StaffPurchase purchase);
        DbResult deleteStaffPurchase(int id);
        List<SalaryAddition> getSalaryAdditions(StaffSalaryFilter filter);
        DbResult createOrUpdateSalaryAddition(SalaryAddition addition);
        DbResult deleteSalaryAddition(int id);
    }
}
