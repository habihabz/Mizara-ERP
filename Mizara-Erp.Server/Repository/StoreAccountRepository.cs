using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class StoreAccountRepository : IStoreAccount
    {
        private readonly DBContext db;

        public StoreAccountRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value, int size = 0)
        {
            var prm = new SqlParameter(name, type) { Value = value ?? DBNull.Value };
            if (size > 0) prm.Size = size;
            return prm;
        }

        private List<Dictionary<string, object?>> rows(string sql, CommandType type, params SqlParameter[] parms)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = sql;
                cmd.CommandType = type;
                cmd.Parameters.AddRange(parms);
                using var reader = cmd.ExecuteReader();
                var list = new List<Dictionary<string, object?>>();
                while (reader.Read())
                {
                    var row = new Dictionary<string, object?>(reader.FieldCount);
                    for (var i = 0; i < reader.FieldCount; i++)
                        row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
                    list.Add(row);
                }
                return list;
            }
            finally
            {
                if (opened) conn.Close();
            }
        }

        private List<Dictionary<string, object?>> sp(string name, params SqlParameter[] parms) => rows("dbo." + name, CommandType.StoredProcedure, parms);

        private DbResult result(string name, params SqlParameter[] parms)
        {
            var r = sp(name, parms).FirstOrDefault();
            return r == null ? new DbResult { id = 0, message = "No result" }
                             : new DbResult { id = Convert.ToInt32(r["id"]), message = r["message"]?.ToString() ?? "" };
        }

        public Dictionary<string, object?>? getCustomer(int id) => sp("shopGetCustomer", p("@id", SqlDbType.Int, id)).FirstOrDefault();

        public Dictionary<string, object?>? getCustomerForLogin(string login) =>
            sp("shopGetCustomerForLogin", p("@login", SqlDbType.VarChar, login, 150)).FirstOrDefault();

        public void recordLogin(int id, bool ok) =>
            sp("shopRecordLogin", p("@id", SqlDbType.Int, id), p("@ok", SqlDbType.Char, ok ? "Y" : "N", 1));

        public DbResult register(string name, string? username, string? email, string? phone, string passwordHash) =>
            result("shopRegisterCustomer",
                p("@name", SqlDbType.NVarChar, name, 100), p("@username", SqlDbType.VarChar, username, 30),
                p("@email", SqlDbType.VarChar, email, 150), p("@phone", SqlDbType.VarChar, phone, 20),
                p("@hash", SqlDbType.VarChar, passwordHash, 200));

        public DbResult googleLogin(string sub, string? email, bool emailVerified, string? name, string? picture) =>
            result("shopGoogleLogin",
                p("@sub", SqlDbType.VarChar, sub, 100), p("@email", SqlDbType.VarChar, email, 150),
                p("@email_verified", SqlDbType.Char, emailVerified ? "Y" : "N", 1),
                p("@name", SqlDbType.NVarChar, name, 100), p("@picture", SqlDbType.VarChar, picture, 400));

        public DbResult updateCustomer(int id, string json) =>
            result("shopUpdateCustomer", p("@id", SqlDbType.Int, id), p("@json", SqlDbType.NVarChar, json));

        public string? getPasswordHash(int id) =>
            sp("shopGetPasswordHash", p("@id", SqlDbType.Int, id)).FirstOrDefault()?["sc_password_hash"]?.ToString();

        public DbResult setPassword(int id, string hash) =>
            result("shopSetPassword", p("@id", SqlDbType.Int, id), p("@hash", SqlDbType.VarChar, hash, 200));

        public List<Dictionary<string, object?>> getAddresses(int customer) => sp("shopGetAddresses", p("@customer", SqlDbType.Int, customer));

        public DbResult saveAddress(int customer, string json) =>
            result("shopSaveAddress", p("@customer", SqlDbType.Int, customer), p("@json", SqlDbType.NVarChar, json));

        public DbResult deleteAddress(int customer, int id) =>
            result("shopDeleteAddress", p("@customer", SqlDbType.Int, customer), p("@id", SqlDbType.Int, id));

        public string getConstant(string key) =>
            rows("SELECT cn_value FROM dbo.Constants WHERE cn_key = @key", CommandType.Text, p("@key", SqlDbType.VarChar, key, 100))
                .FirstOrDefault()?["cn_value"]?.ToString()?.Trim() ?? "";

        public List<Dictionary<string, object?>> getShopCustomers(string search) =>
            sp("getShopCustomers", p("@search", SqlDbType.NVarChar, (search ?? "").Trim(), 100));

        public DbResult setShopCustomerActive(int id, bool active) =>
            result("setShopCustomerActive", p("@id", SqlDbType.Int, id), p("@active", SqlDbType.Char, active ? "Y" : "N", 1));
    }
}
