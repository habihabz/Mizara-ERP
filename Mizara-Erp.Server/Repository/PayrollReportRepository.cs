using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class PayrollReportRepository : IPayrollReport
    {
        private DBContext db;
        public PayrollReportRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public List<PayrollReport> getPayrollReport(PayrollFilter filter)
        {
            var parms = new[]
            {
                param("employee", SqlDbType.Int, filter.employee),
                param("shop", SqlDbType.Int, filter.shop),
                param("pay_type", SqlDbType.VarChar, filter.pay_type ?? ""),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date),
            };
            return db.Set<PayrollReport>().FromSqlRaw(
                "EXEC dbo.getPayrollReport @employee, @shop, @pay_type, @from_date, @to_date", parms
            ).ToList();
        }
    }
}
