using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class ShopOrderRepository : IShopOrder
    {
        private readonly DBContext db;

        public ShopOrderRepository(DBContext _db)
        {
            db = _db;
        }

        // ───────── helpers ─────────
        private static SqlParameter p(string name, SqlDbType type, object? value, int size = 0)
        {
            var prm = new SqlParameter(name, type) { Value = value ?? DBNull.Value };
            if (size > 0) prm.Size = size;
            return prm;
        }

        private static SqlParameter dec(string name, decimal? value) =>
            new(name, SqlDbType.Decimal) { Precision = 14, Scale = 2, Value = (object?)value ?? DBNull.Value };

        /// <summary>Runs a stored procedure and returns every result set (DBNull → null).</summary>
        private List<List<Dictionary<string, object?>>> sets(string proc, params SqlParameter[] parms)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "dbo." + proc;
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.CommandTimeout = 60;
                cmd.Parameters.AddRange(parms);
                using var reader = cmd.ExecuteReader();
                var all = new List<List<Dictionary<string, object?>>>();
                do
                {
                    var list = new List<Dictionary<string, object?>>();
                    while (reader.Read())
                    {
                        var row = new Dictionary<string, object?>(reader.FieldCount);
                        for (var i = 0; i < reader.FieldCount; i++)
                            row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
                        list.Add(row);
                    }
                    all.Add(list);
                } while (reader.NextResult());
                return all;
            }
            finally
            {
                if (opened) conn.Close();
            }
        }

        private List<Dictionary<string, object?>> sp(string proc, params SqlParameter[] parms) =>
            sets(proc, parms).FirstOrDefault() ?? new();

        private Dictionary<string, object?>? first(string proc, params SqlParameter[] parms) => sp(proc, parms).FirstOrDefault();

        private DbResult result(string proc, params SqlParameter[] parms)
        {
            var r = first(proc, parms);
            return r == null ? new DbResult { id = 0, message = "No result" }
                             : new DbResult { id = Convert.ToInt32(r["id"]), message = r["message"]?.ToString() ?? "" };
        }

        // ───────── shop (customer) ─────────
        public Dictionary<string, object?>? placeOrder(int customer, string json) =>
            first("shopPlaceOrder", p("@customer", SqlDbType.Int, customer), p("@json", SqlDbType.NVarChar, json, -1));

        public DbResult setRazorpayOrder(int id, string razorpayOrderId) =>
            result("shopSetRazorpayOrder", p("@id", SqlDbType.Int, id), p("@rzp", SqlDbType.VarChar, razorpayOrderId, 40));

        public Dictionary<string, object?>? markOrderPaid(string razorpayOrderId, string paymentId, string source) =>
            first("shopMarkOrderPaid", p("@rzp", SqlDbType.VarChar, razorpayOrderId, 40), p("@payment", SqlDbType.VarChar, paymentId, 40),
                  p("@source", SqlDbType.VarChar, source, 12));

        public DbResult customerCancel(int customer, string no, string reason) =>
            result("shopCustomerCancelOrder", p("@customer", SqlDbType.Int, customer), p("@no", SqlDbType.VarChar, no, 20),
                   p("@reason", SqlDbType.NVarChar, reason, 300));

        public void expirePendingOrders() => sets("shopExpirePendingOrders");

        public List<Dictionary<string, object?>> getOrders(int customer) => sp("shopGetOrders", p("@customer", SqlDbType.Int, customer));

        public List<List<Dictionary<string, object?>>> getOrder(string no, int? customer, string? phone) =>
            sets("shopGetOrder", p("@no", SqlDbType.VarChar, no, 20), p("@customer", SqlDbType.Int, customer), p("@phone", SqlDbType.VarChar, phone, 20));

        // ───────── ERP ─────────
        public List<Dictionary<string, object?>> getShopOrders(ShopOrderFilter f) =>
            sp("getShopOrders", p("@status", SqlDbType.VarChar, f.status ?? "", 20), p("@from_date", SqlDbType.Date, f.from_date?.Date),
               p("@to_date", SqlDbType.Date, f.to_date?.Date), p("@search", SqlDbType.NVarChar, f.search ?? "", 100),
               p("@payment", SqlDbType.VarChar, f.payment ?? "", 20));

        public List<Dictionary<string, object?>> getShopOrderCounts() => sp("getShopOrderCounts");

        public List<List<Dictionary<string, object?>>> getShopOrder(int id) => sets("getShopOrder", p("@id", SqlDbType.Int, id));

        public DbResult updateStatus(int id, string status, string? note, int user) =>
            result("updateShopOrderStatus", p("@id", SqlDbType.Int, id), p("@status", SqlDbType.VarChar, status, 20),
                   p("@note", SqlDbType.NVarChar, note, 500), p("@user", SqlDbType.Int, user));

        public DbResult cancel(int id, string reason, int user) =>
            result("cancelShopOrder", p("@id", SqlDbType.Int, id), p("@reason", SqlDbType.NVarChar, reason, 300), p("@user", SqlDbType.Int, user));

        public DbResult addNote(int id, string note, bool isPublic, int user) =>
            result("addShopOrderNote", p("@id", SqlDbType.Int, id), p("@note", SqlDbType.NVarChar, note, 500),
                   p("@public", SqlDbType.Char, isPublic ? "Y" : "N", 1), p("@user", SqlDbType.Int, user));

        public DbResult markRefunded(int id, string? note, int user) =>
            result("markShopOrderRefunded", p("@id", SqlDbType.Int, id), p("@note", SqlDbType.NVarChar, note, 500), p("@user", SqlDbType.Int, user));

        public DbResult updatePackage(int id, int weight, decimal? length, decimal? width, decimal? height, int user) =>
            result("updateShopOrderPackage", p("@id", SqlDbType.Int, id), p("@weight", SqlDbType.Int, weight),
                   dec("@length", length), dec("@width", width), dec("@height", height), p("@user", SqlDbType.Int, user));

        // ───────── Delhivery ─────────
        public List<int> getOrdersToPush() => sp("getShopOrdersToPush").Select(r => Convert.ToInt32(r["so_id"])).ToList();

        public List<Dictionary<string, object?>> getOrdersToTrack() => sp("getShopOrdersToTrack");

        public DbResult setShipment(int id, string? awb, string? error, int? user) =>
            result("setShopOrderShipment", p("@id", SqlDbType.Int, id), p("@awb", SqlDbType.VarChar, awb, 30),
                   p("@error", SqlDbType.NVarChar, error, 500), p("@user", SqlDbType.Int, user));

        public DbResult clearShipment(int id, int? user) =>
            result("clearShopOrderShipment", p("@id", SqlDbType.Int, id), p("@user", SqlDbType.Int, user));

        public DbResult updateTracking(int id, string? newStatus, string? courierStatus, string? statusType, DateTime? statusDate,
                                       string? location, string? instructions, DateTime? expected) =>
            result("updateShopOrderTracking", p("@id", SqlDbType.Int, id), p("@new_status", SqlDbType.VarChar, newStatus, 20),
                   p("@cstatus", SqlDbType.NVarChar, cut(courierStatus, 60), 60), p("@ctype", SqlDbType.VarChar, cut(statusType, 5), 5),
                   p("@cdate", SqlDbType.DateTime, statusDate), p("@location", SqlDbType.NVarChar, cut(location, 100), 100),
                   p("@instructions", SqlDbType.NVarChar, cut(instructions, 300), 300), p("@expected", SqlDbType.DateTime, expected));

        private static string? cut(string? s, int max) => s == null ? null : (s.Length > max ? s[..max] : s);

        public string getConstant(string key)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "SELECT cn_value FROM dbo.Constants WHERE cn_key = @key";
                cmd.Parameters.Add(p("@key", SqlDbType.VarChar, key, 50));
                return (cmd.ExecuteScalar() as string)?.Trim() ?? "";
            }
            finally
            {
                if (opened) conn.Close();
            }
        }
    }
}
