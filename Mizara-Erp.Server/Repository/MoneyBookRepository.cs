using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Data.Common;
using System.Globalization;

namespace Mizara_Erp.Server.Repository
{
    /// <summary>Money book: pots (cash box, change, petty, savings, banks, owner), movements, entries, month-end journal.</summary>
    public class MoneyBookRepository : IMoneyBook
    {
        private readonly DBContext db;
        public MoneyBookRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private int userId(string username) =>
            db.Users.Where(u => u.u_username == username).Select(u => u.u_id).FirstOrDefault();

        private DbResult one(string sql, params SqlParameter[] parms) =>
            db.Set<DbResult>().FromSqlRaw(sql, parms).ToList().FirstOrDefault() ?? new DbResult { message = "No result" };

        private static List<Dictionary<string, object?>> readSet(DbDataReader r)
        {
            var list = new List<Dictionary<string, object?>>();
            while (r.Read())
            {
                var row = new Dictionary<string, object?>(r.FieldCount);
                for (int i = 0; i < r.FieldCount; i++)
                {
                    var v = r.GetValue(i);
                    row[r.GetName(i)] = v == DBNull.Value ? null : v is DateTime d && d.TimeOfDay == TimeSpan.Zero ? d.ToString("yyyy-MM-dd") : v;
                }
                list.Add(row);
            }
            return list;
        }

        /// <summary>Runs a procedure and returns its result sets.</summary>
        private List<List<Dictionary<string, object?>>> exec(string proc, params SqlParameter[] parms)
        {
            var sets = new List<List<Dictionary<string, object?>>>();
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = proc;
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.CommandTimeout = 120;
                cmd.Parameters.AddRange(parms);
                using var r = cmd.ExecuteReader();
                do { sets.Add(readSet(r)); } while (r.NextResult());
            }
            finally
            {
                if (opened) conn.Close();
            }
            return sets;
        }

        public List<Dictionary<string, object?>> getMoneyPots(MoneyBookFilter f) =>
            exec("dbo.getMoneyPots", param("shop", SqlDbType.Int, f.shop),
                 param("active_only", SqlDbType.Char, f.all ? "N" : "Y")).FirstOrDefault() ?? new();

        public MoneyBookResult getMoneyBook(MoneyBookFilter f)
        {
            var sets = exec("dbo.getMoneyBook",
                param("shop", SqlDbType.Int, f.shop),
                param("pot", SqlDbType.Int, f.pot),
                param("from_date", SqlDbType.Date, f.from_date),
                param("to_date", SqlDbType.Date, f.to_date));
            return new MoneyBookResult { pots = sets.ElementAtOrDefault(0) ?? new(), rows = sets.ElementAtOrDefault(1) ?? new() };
        }

        public MoneyBookResult getMoneyBookJournal(MoneyBookFilter f)
        {
            DateTime? month = DateTime.TryParseExact((f.month ?? "").Trim() + "-01", "yyyy-MM-dd", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var d) ? d : f.from_date;
            var sets = exec("dbo.getMoneyBookJournal",
                param("shop", SqlDbType.Int, f.shop),
                param("month", SqlDbType.Date, month));
            return new MoneyBookResult { rows = sets.ElementAtOrDefault(0) ?? new(), pots = sets.ElementAtOrDefault(1) ?? new() };
        }

        /// <summary>Notes in hand per cash pot: pots = book balance + notes total, rows = notes (t, d, c).</summary>
        public MoneyBookResult getMoneyNotes(MoneyBookFilter f)
        {
            var sets = exec("dbo.getMoneyNotes", param("shop", SqlDbType.Int, f.shop));
            return new MoneyBookResult { pots = sets.ElementAtOrDefault(0) ?? new(), rows = sets.ElementAtOrDefault(1) ?? new() };
        }

        public Dictionary<string, object?>? getMoneyEntry(int id) =>
            exec("dbo.getMoneyEntry", param("id", SqlDbType.Int, id)).FirstOrDefault()?.FirstOrDefault();

        public DbResult saveMoneyPot(MoneyPotInput p, string username) =>
            one("EXEC dbo.saveMoneyPot @mp_id, @mp_name, @mp_opening_balance, @mp_opening_date, @mp_active_yn, @mp_ledger, @user, @mp_opening_denoms",
                param("mp_id", SqlDbType.Int, p.mp_id),
                param("mp_name", SqlDbType.NVarChar, p.mp_name ?? ""),
                new SqlParameter("mp_opening_balance", SqlDbType.Decimal) { Precision = 14, Scale = 2, Value = p.mp_opening_balance },
                param("mp_opening_date", SqlDbType.Date, p.mp_opening_date),
                param("mp_active_yn", SqlDbType.Char, p.mp_active_yn ?? "Y"),
                param("mp_ledger", SqlDbType.NVarChar, p.mp_ledger ?? ""),
                param("user", SqlDbType.Int, userId(username)),
                param("mp_opening_denoms", SqlDbType.NVarChar, string.IsNullOrWhiteSpace(p.mp_opening_denoms) ? null : p.mp_opening_denoms));

        public DbResult createOrUpdateMoneyEntry(MoneyEntryInput e, string username) =>
            one("EXEC dbo.createOrUpdateMoneyEntry @me_id, @me_shop, @me_date, @me_kind, @me_from_pot, @me_to_pot, @me_amount, @me_remarks, @user, @me_denoms, @me_to_denoms",
                param("me_id", SqlDbType.Int, e.me_id),
                param("me_shop", SqlDbType.Int, e.me_shop),
                param("me_date", SqlDbType.Date, e.me_date),
                param("me_kind", SqlDbType.VarChar, e.me_kind ?? ""),
                param("me_from_pot", SqlDbType.Int, e.me_from_pot ?? 0),
                param("me_to_pot", SqlDbType.Int, e.me_to_pot ?? 0),
                new SqlParameter("me_amount", SqlDbType.Decimal) { Precision = 14, Scale = 2, Value = e.me_amount },
                param("me_remarks", SqlDbType.NVarChar, e.me_remarks ?? ""),
                param("user", SqlDbType.Int, userId(username)),
                param("me_denoms", SqlDbType.NVarChar, string.IsNullOrWhiteSpace(e.me_denoms) ? null : e.me_denoms),
                param("me_to_denoms", SqlDbType.NVarChar, string.IsNullOrWhiteSpace(e.me_to_denoms) ? null : e.me_to_denoms));

        public DbResult deleteMoneyEntry(int id) =>
            one("EXEC dbo.deleteMoneyEntry @id", param("id", SqlDbType.Int, id));
    }
}
