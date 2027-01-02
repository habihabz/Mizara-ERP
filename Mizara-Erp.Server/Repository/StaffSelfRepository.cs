using System.Data;
using System.Data.Common;
using System.Globalization;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Repository
{
    public class StaffSelfRepository : IStaffSelf
    {
        private readonly DBContext db;
        public StaffSelfRepository(DBContext _db) { db = _db; }

        private static SqlParameter p(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private static SqlParameter dec(string name, decimal? value) =>
            new SqlParameter(name, SqlDbType.Decimal) { Precision = 9, Scale = 6, Value = (object?)value ?? DBNull.Value };

        private static SqlParameter money(string name, decimal? value) =>
            new SqlParameter(name, SqlDbType.Decimal) { Precision = 18, Scale = 2, Value = (object?)value ?? DBNull.Value };

        private static string? month(string? m) =>
            DateTime.TryParseExact((m ?? "").Trim() + "-01", "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)
                ? d.ToString("yyyy-MM") : null;

        /// <summary>Runs a procedure and returns every result set as a list of rows (column → value).</summary>
        private List<List<Dictionary<string, object?>>> sets(string proc, params SqlParameter[] parms)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = proc;
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.Parameters.AddRange(parms);
                using var r = cmd.ExecuteReader();
                var all = new List<List<Dictionary<string, object?>>>();
                do
                {
                    var rows = new List<Dictionary<string, object?>>();
                    while (r.Read())
                    {
                        var row = new Dictionary<string, object?>();
                        for (int i = 0; i < r.FieldCount; i++) row[r.GetName(i)] = r.IsDBNull(i) ? null : r.GetValue(i);
                        rows.Add(row);
                    }
                    all.Add(rows);
                } while (r.NextResult());
                return all;
            }
            finally { if (opened) conn.Close(); }
        }

        private DbResult one(string proc, params SqlParameter[] parms)
        {
            var row = sets(proc, parms).FirstOrDefault()?.FirstOrDefault();
            if (row == null) return new DbResult { message = "No result" };
            return new DbResult { id = Convert.ToInt32(row["id"]), message = row["message"]?.ToString() ?? "" };
        }

        private int userId(string username) =>
            db.Users.Where(u => u.u_username == username).Select(u => u.u_id).FirstOrDefault();

        public bool isSupervisor(string username)
        {
            var row = sets("dbo.sp_executesql",
                p("stmt", SqlDbType.NVarChar, "SELECT dbo.fn_isStaffSupervisor(@u) AS yn"),
                p("params", SqlDbType.NVarChar, "@u NVARCHAR(100)"),
                p("u", SqlDbType.NVarChar, username)).FirstOrDefault()?.FirstOrDefault();
            return row?["yn"]?.ToString() == "Y";
        }

        public bool canManageAttendance(string username)
        {
            var row = sets("dbo.sp_executesql",
                p("stmt", SqlDbType.NVarChar, "SELECT dbo.fn_canManageAttendance(@u) AS yn"),
                p("params", SqlDbType.NVarChar, "@u NVARCHAR(100)"),
                p("u", SqlDbType.NVarChar, username)).FirstOrDefault()?.FirstOrDefault();
            return row?["yn"]?.ToString() == "Y";
        }

        public Dictionary<string, object?> getAttendanceBoard(DateTime? date, int shop)
        {
            var s = sets("dbo.getAttendanceBoard", p("date", SqlDbType.Date, date?.Date), p("shop", SqlDbType.Int, shop));
            return new Dictionary<string, object?>
            {
                ["staff"] = s.ElementAtOrDefault(0) ?? new(),
                ["openDays"] = s.ElementAtOrDefault(1) ?? new(),
                ["corrections"] = s.ElementAtOrDefault(2) ?? new(),
            };
        }

        public Dictionary<string, object?> getMyStaffHome(string username, string? m)
        {
            var s = sets("dbo.getMyStaffHome", p("username", SqlDbType.NVarChar, username), p("month", SqlDbType.VarChar, month(m) ?? ""));
            List<Dictionary<string, object?>> at(int i) => s.Count > i ? s[i] : new();
            return new Dictionary<string, object?>
            {
                ["profile"] = at(0).FirstOrDefault(),
                ["pay"] = at(1).FirstOrDefault(),
                ["lastPayout"] = at(2).FirstOrDefault(),
                ["attendance"] = at(3),
                ["advances"] = at(4),
                ["purchases"] = at(5),
                ["payslips"] = at(6),
                ["shops"] = at(7),
                ["salaryMonths"] = at(8),
                ["additions"] = at(9),
            };
        }

        private DbResult self(string proc, string username, SelfAttendanceInput i, string ip) =>
            one(proc, p("username", SqlDbType.NVarChar, username), dec("lat", i.lat), dec("lng", i.lng),
                p("accuracy", SqlDbType.Int, i.accuracy), p("ip", SqlDbType.VarChar, ip));

        public DbResult startMyAttendance(string username, SelfAttendanceInput i, string ip) =>
            one("dbo.startMyAttendance", p("username", SqlDbType.NVarChar, username), dec("lat", i.lat), dec("lng", i.lng),
                p("accuracy", SqlDbType.Int, i.accuracy), p("ip", SqlDbType.VarChar, ip), p("at_shop", SqlDbType.Int, i.shop ?? 0));
        public DbResult endMyAttendance(string username, SelfAttendanceInput input, string ip) => self("dbo.endMyAttendance", username, input, ip);

        public Dictionary<string, object?> getSalarySlip(int id, string username)
        {
            var s = sets("dbo.getSalarySlip", p("id", SqlDbType.Int, id), p("username", SqlDbType.NVarChar, username));
            return new Dictionary<string, object?>
            {
                ["slip"] = s.ElementAtOrDefault(0)?.FirstOrDefault(),
                ["advances"] = s.ElementAtOrDefault(1) ?? new(),
                ["purchases"] = s.ElementAtOrDefault(2) ?? new(),
                ["additions"] = s.ElementAtOrDefault(3) ?? new(),
            };
        }

        public DbResult releaseSalary(SalaryReleaseInput i, string username) =>
            one("dbo.releaseSalary", p("employee", SqlDbType.Int, i.employee), p("month", SqlDbType.VarChar, month(i.month) ?? ""),
                p("paid_mode", SqlDbType.VarChar, i.paid_mode ?? "Cash"), p("account", SqlDbType.Int, i.account),
                p("paid_date", SqlDbType.Date, i.paid_date?.Date), p("remarks", SqlDbType.NVarChar, i.remarks ?? ""),
                p("user", SqlDbType.Int, userId(username)), p("pot", SqlDbType.Int, i.pot), p("denoms", SqlDbType.NVarChar, i.denoms),
                money("amount", i.amount), money("net", i.net),
                p("extra_type", SqlDbType.VarChar, i.extra_type));

        public DbResult unreleaseSalary(int id) => one("dbo.unreleaseSalary", p("id", SqlDbType.Int, id));

        public List<ShopLocation> getShopLocations() =>
            sets("dbo.getShopLocations").FirstOrDefault()?.Select(r => new ShopLocation
            {
                s_id = Convert.ToInt32(r["s_id"]),
                s_name = r["s_name"]?.ToString(),
                s_active_yn = r["s_active_yn"]?.ToString(),
                s_latitude = r["s_latitude"] as decimal?,
                s_longitude = r["s_longitude"] as decimal?,
                s_geofence_m = Convert.ToInt32(r["s_geofence_m"] ?? 100),
                s_wifi_ips = r["s_wifi_ips"]?.ToString(),
                s_staff_count = Convert.ToInt32(r["s_staff_count"] ?? 0),
            }).ToList() ?? new();

        public DbResult updateShopLocation(ShopLocation s, string username) =>
            one("dbo.updateShopLocation", p("id", SqlDbType.Int, s.s_id), dec("lat", s.s_latitude), dec("lng", s.s_longitude),
                p("radius", SqlDbType.Int, s.s_geofence_m), p("ips", SqlDbType.NVarChar, s.s_wifi_ips ?? ""),
                p("user", SqlDbType.Int, userId(username)));
    }
}
