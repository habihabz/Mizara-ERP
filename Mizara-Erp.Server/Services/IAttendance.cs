using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IAttendance
    {
        List<Attendance> getAttendances(AttendanceFilter filter);
        Attendance getAttendance(int id);
        DbResult createOrUpdateAttendance(Attendance attendance);
        DbResult deleteAttendance(int id);
        List<AttendanceImportResult> importAttendance(AttendanceImportInput input, string username);
    }
}
