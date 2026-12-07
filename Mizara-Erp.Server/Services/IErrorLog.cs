using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IErrorLog
    {
        DbResult createOrUpdateErrorLog(ErrorLog ErrorLog);
        DbResult deleteErrorLog(int id);
        ErrorLog getErrorLog(int id);
        List<ErrorLog> getErrorLogs(RequestParams requestParams);
    }
}
