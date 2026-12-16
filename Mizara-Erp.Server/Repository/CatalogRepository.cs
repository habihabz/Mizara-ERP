using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class CatalogRepository : ICatalog
    {
        private readonly DBContext db;

        public CatalogRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private static string yn(bool b) => b ? "Y" : "N";

        /// <summary>Run a read SP and return its rows (column -> value, DBNull -> null).</summary>
        private List<Dictionary<string, object?>> rows(string sp, params SqlParameter[] parms)
        {
            var conn = db.Database.GetDbConnection();
            var opened = conn.State != ConnectionState.Open;
            if (opened) conn.Open();
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "dbo." + sp;
                cmd.CommandType = CommandType.StoredProcedure;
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

        private DbResult write(string sp, string json, int user) =>
            db.Set<DbResult>().FromSqlRaw($"EXEC dbo.{sp} @json, @user",
                p("json", SqlDbType.NVarChar, json), p("user", SqlDbType.Int, user))
              .ToList().FirstOrDefault() ?? new DbResult();

        private DbResult byId(string sp, int id) =>
            db.Set<DbResult>().FromSqlRaw($"EXEC dbo.{sp} @id", p("id", SqlDbType.Int, id))
              .ToList().FirstOrDefault() ?? new DbResult();

        // ─── Categories ───
        public List<Dictionary<string, object?>> getCategories(bool activeOnly) =>
            rows("getCategories", p("@active_only", SqlDbType.Char, yn(activeOnly)));
        public DbResult createOrUpdateCategory(string json, int user) => write("createOrUpdateCategory", json, user);
        public DbResult deleteCategory(int id) => byId("deleteCategory", id);

        // ─── Brands ───
        public List<Dictionary<string, object?>> getBrands(bool activeOnly) =>
            rows("getBrands", p("@active_only", SqlDbType.Char, yn(activeOnly)));
        public DbResult createOrUpdateBrand(string json, int user) => write("createOrUpdateBrand", json, user);
        public DbResult deleteBrand(int id) => byId("deleteBrand", id);

        // ─── Attributes ───
        public List<Dictionary<string, object?>> getAttributes(bool activeOnly) =>
            rows("getAttributes", p("@active_only", SqlDbType.Char, yn(activeOnly)));
        public List<Dictionary<string, object?>> getAttributeValues(int attribute, bool activeOnly) =>
            rows("getAttributeValues", p("@attribute", SqlDbType.Int, attribute), p("@active_only", SqlDbType.Char, yn(activeOnly)));
        public DbResult createOrUpdateAttribute(string json, int user) => write("createOrUpdateAttribute", json, user);
        public DbResult deleteAttribute(int id) => byId("deleteAttribute", id);

        // ─── Products ───
        public List<Dictionary<string, object?>> getProducts(ProductFilter f) =>
            rows("getProducts",
                p("@category", SqlDbType.Int, f.category),
                p("@brand", SqlDbType.Int, f.brand),
                p("@status", SqlDbType.VarChar, f.status ?? ""),
                p("@online", SqlDbType.VarChar, f.online ?? ""),
                p("@search", SqlDbType.NVarChar, (f.search ?? "").Trim()));

        public ProductDetail? getProduct(int id)
        {
            var product = rows("getProduct", p("@id", SqlDbType.Int, id)).FirstOrDefault();
            if (product == null) return null;
            return new ProductDetail
            {
                product = product,
                variants = rows("getProductVariants", p("@product", SqlDbType.Int, id)),
                images = rows("getProductImages", p("@product", SqlDbType.Int, id)),
                specs = rows("getProductSpecs", p("@product", SqlDbType.Int, id)),
            };
        }

        public DbResult saveProduct(string json, int user) => write("saveProduct", json, user);
        public DbResult deleteProduct(int id) => byId("deleteProduct", id);

        // ─── Stock ───
        public DbResult adjustStock(StockAdjustRequest r) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.adjustStock @variant, @qty, @type, @remarks, @user",
                    p("variant", SqlDbType.Int, r.variant),
                    new SqlParameter("qty", SqlDbType.Decimal) { Precision = 12, Scale = 2, Value = r.qty },
                    p("type", SqlDbType.VarChar, r.type ?? ""),
                    p("remarks", SqlDbType.NVarChar, r.remarks ?? ""),
                    p("user", SqlDbType.Int, r.user))
              .ToList().FirstOrDefault() ?? new DbResult();

        public List<Dictionary<string, object?>> getStockLedger(int variant) =>
            rows("getStockLedger", p("@variant", SqlDbType.Int, variant));
    }
}
