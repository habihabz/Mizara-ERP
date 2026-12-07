using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;


namespace Mizara_Erp.Server.Repository
{
    public class ErrorLogRepository : IErrorLog
    {
        private DBContext db;
        public ErrorLogRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult createOrUpdateErrorLog(ErrorLog errorlog)
        {
            var el_id = new SqlParameter("el_id", errorlog.el_id + "");
            var el_controller = new SqlParameter("el_controller", errorlog.el_controller + "");
            var el_page = new SqlParameter("el_page", errorlog.el_page + "");
            var el_action = new SqlParameter("el_action", errorlog.el_action + "");
            var el_error = new SqlParameter("el_error", errorlog.el_error + "");
            var el_cre_by = new SqlParameter("el_cre_by", errorlog.el_cre_by + "");
          
          
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.createOrUpdateErrorLog @el_id,@el_controller,@el_page,@el_action,@el_error,@el_cre_by;",
                el_id, el_controller, el_page, el_action, el_error, el_cre_by).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public DbResult deleteErrorLog(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteErrorLog @id;", _id).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public ErrorLog getErrorLog(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var errorlog = db.Set<ErrorLog>().FromSqlRaw("EXEC dbo.getErrorLog @id;", _id).ToList().FirstOrDefault() ?? new ErrorLog();
            return errorlog;
        }

        public List<ErrorLog> getErrorLogs(RequestParams requestParams)
        {
            var details = new SqlParameter("details", requestParams.details + "");
            var dateRange = new SqlParameter("dateRange", requestParams.dateRange + "");
            var errorlogs = db.Set<ErrorLog>().FromSqlRaw("EXEC dbo.getErrorLogs @details,@dateRange;", details, dateRange).ToList();
            return errorlogs;

        }
    }
}
