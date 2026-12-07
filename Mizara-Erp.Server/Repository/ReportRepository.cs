using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class ReportRepository : IReport
    {
        private DBContext db;
        public ReportRepository(DBContext _db)
        {
            db = _db;
        }

        // Pattern for every report (stored procedure -> DataTable):
        //
        // public DataTable getSalesReport(ReportParms reportParms)
        // {
        //     var dataTable = new DataTable();
        //     using (var connection = db.Database.GetDbConnection())
        //     {
        //         connection.Open();
        //         using var command = connection.CreateCommand();
        //         command.CommandText = "getSalesReport";
        //         command.CommandType = CommandType.StoredProcedure;
        //         command.Parameters.Add(new SqlParameter("@rp_date_range", reportParms.rp_date_range ?? ""));
        //         command.Parameters.Add(new SqlParameter("@rp_user", reportParms.rp_user));
        //         using var reader = command.ExecuteReader();
        //         dataTable.Load(reader);
        //     }
        //     return dataTable;
        // }
    }
}
