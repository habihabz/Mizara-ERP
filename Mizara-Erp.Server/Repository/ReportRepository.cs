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

        // HR dashboard: rp_shop (0 = all), rp_month yyyy-MM (blank = this month), rp_flag = months of trend
        public DataTable getHrDashboard(ReportParms reportParms)
        {
            int months = int.TryParse(reportParms.rp_flag, out var m) ? m : 12;
            var dataTable = new DataTable();
            using (var connection = db.Database.GetDbConnection())
            {
                connection.Open();
                using var command = connection.CreateCommand();
                command.CommandText = "getHrDashboard";
                command.CommandType = CommandType.StoredProcedure;
                command.Parameters.Add(new SqlParameter("@shop", reportParms.rp_shop ?? 0));
                command.Parameters.Add(new SqlParameter("@month", reportParms.rp_month ?? ""));
                command.Parameters.Add(new SqlParameter("@months", months));
                using var reader = command.ExecuteReader();
                dataTable.Load(reader);
            }
            return dataTable;
        }

        // Mobile ERP dashboard: rp_shop (0 = all) -> one row of today's / this month's KPIs
        public DataTable getMobileDashboard(ReportParms reportParms)
        {
            var dataTable = new DataTable();
            using (var connection = db.Database.GetDbConnection())
            {
                connection.Open();
                using var command = connection.CreateCommand();
                command.CommandText = "getMobileDashboard";
                command.CommandType = CommandType.StoredProcedure;
                command.Parameters.Add(new SqlParameter("@shop", reportParms.rp_shop ?? 0));
                using var reader = command.ExecuteReader();
                dataTable.Load(reader);
            }
            return dataTable;
        }
    }
}
