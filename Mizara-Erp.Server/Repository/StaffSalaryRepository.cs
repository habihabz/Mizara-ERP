using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Globalization;

namespace Mizara_Erp.Server.Repository
{
    public class StaffSalaryRepository : IStaffSalary
    {
        private readonly DBContext db;
        public StaffSalaryRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        /// <summary>"yyyy-MM" → first day of that month, else null.</summary>
        private static DateTime? monthStart(string? month) =>
            DateTime.TryParseExact((month ?? "").Trim() + "-01", "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d : null;

        private DbResult one(string sql, params SqlParameter[] parms) =>
            db.Set<DbResult>().FromSqlRaw(sql, parms).ToList().FirstOrDefault() ?? new DbResult { message = "No result" };

        public List<SalarySheetRow> getSalarySheet(StaffSalaryFilter f)
        {
            var m = monthStart(f.month);
            return db.Set<SalarySheetRow>().FromSqlRaw("EXEC dbo.getSalarySheet @month, @shop, @employee",
                param("month", SqlDbType.VarChar, m?.ToString("yyyy-MM") ?? ""),
                param("shop", SqlDbType.Int, f.shop),
                param("employee", SqlDbType.Int, f.employee)).ToList();
        }

        public List<SalaryAdvance> getSalaryAdvances(StaffSalaryFilter f) =>
            db.Set<SalaryAdvance>().FromSqlRaw("EXEC dbo.getSalaryAdvances @employee, @shop, @month",
                param("employee", SqlDbType.Int, f.employee),
                param("shop", SqlDbType.Int, f.shop),
                param("month", SqlDbType.Date, monthStart(f.month))).ToList();

        public DbResult createOrUpdateSalaryAdvance(SalaryAdvance a) =>
            one("EXEC dbo.createOrUpdateSalaryAdvance @sa_id, @sa_employee, @sa_date, @sa_month, @sa_amount, @sa_payment_mode, @sa_account, @sa_remarks, @user, @sa_pot, @sa_denoms",
                param("sa_id", SqlDbType.Int, a.sa_id),
                param("sa_employee", SqlDbType.Int, a.sa_employee),
                param("sa_date", SqlDbType.Date, a.sa_date.Date),
                param("sa_month", SqlDbType.Date, a.sa_month?.Date),
                new SqlParameter("sa_amount", SqlDbType.Decimal) { Precision = 18, Scale = 2, Value = a.sa_amount },
                param("sa_payment_mode", SqlDbType.VarChar, a.sa_payment_mode ?? "Cash"),
                param("sa_account", SqlDbType.Int, a.sa_account),
                param("sa_remarks", SqlDbType.NVarChar, a.sa_remarks ?? ""),
                param("user", SqlDbType.Int, a.sa_cre_by),
                param("sa_pot", SqlDbType.Int, a.sa_pot),
                param("sa_denoms", SqlDbType.NVarChar, a.sa_denoms));

        public DbResult deleteSalaryAdvance(int id) =>
            one("EXEC dbo.deleteSalaryAdvance @id", new SqlParameter("id", id));

        public List<StaffPurchase> getStaffPurchases(StaffSalaryFilter f) =>
            db.Set<StaffPurchase>().FromSqlRaw("EXEC dbo.getStaffPurchases @employee, @shop, @month",
                param("employee", SqlDbType.Int, f.employee),
                param("shop", SqlDbType.Int, f.shop),
                param("month", SqlDbType.Date, monthStart(f.month))).ToList();

        public DbResult createOrUpdateStaffPurchase(StaffPurchase p) =>
            one("EXEC dbo.createOrUpdateStaffPurchase @stp_id, @stp_employee, @stp_date, @stp_month, @stp_bill_no, @stp_bill_id, @stp_amount, @stp_remarks, @user",
                param("stp_id", SqlDbType.Int, p.stp_id),
                param("stp_employee", SqlDbType.Int, p.stp_employee),
                param("stp_date", SqlDbType.Date, p.stp_date.Date),
                param("stp_month", SqlDbType.Date, p.stp_month?.Date),
                param("stp_bill_no", SqlDbType.NVarChar, p.stp_bill_no),
                param("stp_bill_id", SqlDbType.BigInt, p.stp_bill_id),
                new SqlParameter("stp_amount", SqlDbType.Decimal) { Precision = 18, Scale = 2, Value = p.stp_amount },
                param("stp_remarks", SqlDbType.NVarChar, p.stp_remarks ?? ""),
                param("user", SqlDbType.Int, p.stp_cre_by));

        public DbResult deleteStaffPurchase(int id) =>
            one("EXEC dbo.deleteStaffPurchase @id", new SqlParameter("id", id));

        public List<SalaryAddition> getSalaryAdditions(StaffSalaryFilter f) =>
            db.Set<SalaryAddition>().FromSqlRaw("EXEC dbo.getSalaryAdditions @employee, @shop, @month, @type",
                param("employee", SqlDbType.Int, f.employee),
                param("shop", SqlDbType.Int, f.shop),
                param("month", SqlDbType.Date, monthStart(f.month)),
                param("type", SqlDbType.VarChar, f.type ?? "")).ToList();

        public DbResult createOrUpdateSalaryAddition(SalaryAddition a) =>
            one("EXEC dbo.createOrUpdateSalaryAddition @sad_id, @sad_employee, @sad_type, @sad_date, @sad_month, @sad_amount, @sad_remarks, @user",
                param("sad_id", SqlDbType.Int, a.sad_id),
                param("sad_employee", SqlDbType.Int, a.sad_employee),
                param("sad_type", SqlDbType.VarChar, a.sad_type ?? ""),
                param("sad_date", SqlDbType.Date, a.sad_date.Date),
                param("sad_month", SqlDbType.Date, a.sad_month?.Date),
                new SqlParameter("sad_amount", SqlDbType.Decimal) { Precision = 18, Scale = 2, Value = a.sad_amount },
                param("sad_remarks", SqlDbType.NVarChar, a.sad_remarks ?? ""),
                param("user", SqlDbType.Int, a.sad_cre_by));

        public DbResult deleteSalaryAddition(int id) =>
            one("EXEC dbo.deleteSalaryAddition @id", new SqlParameter("id", id));
    }
}
