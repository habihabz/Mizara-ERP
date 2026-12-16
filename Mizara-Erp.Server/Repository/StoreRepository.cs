using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class StoreRepository : IStore
    {
        private readonly DBContext db;

        public StoreRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value, int size = 0)
        {
            var prm = new SqlParameter(name, type) { Value = value ?? DBNull.Value };
            if (size > 0) prm.Size = size;
            return prm;
        }

        /// <summary>Run an SP and return every result set.</summary>
        private List<List<Dictionary<string, object?>>> sets(string sp, params SqlParameter[] parms)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "dbo." + sp;
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.CommandTimeout = 30;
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

        private List<Dictionary<string, object?>> rows(string sp, params SqlParameter[] parms) =>
            sets(sp, parms).FirstOrDefault() ?? new();

        private static string clip(string? s, int max)
        {
            var t = (s ?? "").Trim();
            return t.Length > max ? t[..max] : t;
        }

        public List<Dictionary<string, object?>> getCategories() => rows("shopGetCategories");

        public List<Dictionary<string, object?>> getBrands() => rows("shopGetBrands");

        public List<List<Dictionary<string, object?>>> getProducts(StoreQuery q) =>
            sets("shopGetProducts",
                p("@category", SqlDbType.VarChar, clip(q.category, 150).ToLowerInvariant(), 150),
                p("@q", SqlDbType.NVarChar, clip(q.q, 100), 100),
                p("@brands", SqlDbType.VarChar, clip(q.brands, 1000), 1000),
                p("@values", SqlDbType.VarChar, clip(q.values, 1000), 1000),
                new SqlParameter("@min", SqlDbType.Decimal) { Precision = 14, Scale = 2, Value = (object?)q.min ?? DBNull.Value },
                new SqlParameter("@max", SqlDbType.Decimal) { Precision = 14, Scale = 2, Value = (object?)q.max ?? DBNull.Value },
                p("@in_stock", SqlDbType.Char, q.stock == "1" ? "Y" : "N", 1),
                p("@flag", SqlDbType.VarChar, clip(q.flag, 10), 10),
                p("@sort", SqlDbType.VarChar, clip(q.sort, 20), 20),
                p("@page", SqlDbType.Int, Math.Clamp(q.page, 1, 1000)),
                p("@size", SqlDbType.Int, Math.Clamp(q.size, 1, 60)));

        public List<List<Dictionary<string, object?>>> getProduct(string slug) =>
            sets("shopGetProduct", p("@slug", SqlDbType.VarChar, clip(slug, 150).ToLowerInvariant(), 150));

        public List<List<Dictionary<string, object?>>> suggest(string q) =>
            sets("shopSuggest", p("@q", SqlDbType.NVarChar, clip(q, 100), 100));

        public List<Dictionary<string, object?>> getCart(IEnumerable<int> variants) =>
            rows("shopGetCart", p("@variants", SqlDbType.VarChar, string.Join(",", variants.Where(v => v > 0).Distinct().Take(50)), 2000));

        public List<Dictionary<string, object?>> getSitemap() => rows("shopGetSitemap");
    }
}
