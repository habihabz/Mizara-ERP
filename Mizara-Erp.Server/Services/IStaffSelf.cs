using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Staff self-service (own attendance / pay / payslips), salary release and shop geofence.</summary>
    public interface IStaffSelf
    {
        bool isSupervisor(string username);
        bool canManageAttendance(string username);
        Dictionary<string, object?> getAttendanceBoard(DateTime? date, int shop);
        Dictionary<string, object?> getMyStaffHome(string username, string? month);
        DbResult startMyAttendance(string username, SelfAttendanceInput input, string ip);
        DbResult endMyAttendance(string username, SelfAttendanceInput input, string ip);
        Dictionary<string, object?> getSalarySlip(int id, string username);
        DbResult releaseSalary(SalaryReleaseInput input, string username);
        DbResult unreleaseSalary(int id);
        List<ShopLocation> getShopLocations();
        DbResult updateShopLocation(ShopLocation shop, string username);
    }
}
