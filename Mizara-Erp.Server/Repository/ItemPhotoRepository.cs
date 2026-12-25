using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Data.Common;

namespace Mizara_Erp.Server.Repository
{
    public class ItemPhotoRepository : IItemPhoto
    {
        private const int MaxPhotos = 12;
        private readonly DBContext db;
        private readonly IWebsite iweb;

        public ItemPhotoRepository(DBContext _db, IWebsite _iweb)
        {
            db = _db;
            iweb = _iweb;
        }

        private static SqlParameter p(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        private DbResult exec(string sql, params SqlParameter[] parms) =>
            db.Set<DbResult>().FromSqlRaw(sql, parms).ToList().FirstOrDefault() ?? new DbResult();

        private int userId(string username) =>
            db.Users.Where(u => u.u_username == username).Select(u => u.u_id).FirstOrDefault();

        /// <summary>Runs a read SP and returns every result set (column -> value, DBNull -> null).</summary>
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
                cmd.Parameters.AddRange(parms);
                using DbDataReader reader = cmd.ExecuteReader();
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

        public List<Dictionary<string, object?>> counts() => sets("getItemPhotoCounts").FirstOrDefault() ?? new();

        public ItemPhotoSet photos(long item)
        {
            var s = sets("getItemPhotos", p("item", SqlDbType.BigInt, item));
            return new ItemPhotoSet { photos = s.ElementAtOrDefault(0) ?? new(), shop = s.ElementAtOrDefault(1) ?? new() };
        }

        public async Task<List<ItemPhotoUploadResult>> upload(ItemPhotoUpload input, List<IFormFile> files, string username)
        {
            var results = new List<ItemPhotoUploadResult>();
            if (input.item <= 0) { results.Add(new ItemPhotoUploadResult { message = "Choose the product first" }); return results; }
            if (files == null || files.Count == 0) { results.Add(new ItemPhotoUploadResult { message = "Please choose a photo" }); return results; }
            var user = userId(username);
            foreach (var f in files.Take(MaxPhotos))
            {
                var res = new ItemPhotoUploadResult { file_name = f.FileName };
                results.Add(res);
                var saved = await iweb.saveWebImage(f);   // checks type (JPG / PNG / WEBP by content) and size (5 MB)
                if (saved.message != "Success") { res.message = saved.message; continue; }
                var r = exec("EXEC dbo.addItemPhoto @item, @code, @name, @barcode, @file, @user",
                    p("item", SqlDbType.BigInt, input.item), p("code", SqlDbType.NVarChar, input.code?.Trim()),
                    p("name", SqlDbType.NVarChar, input.name?.Trim()), p("barcode", SqlDbType.VarChar, input.barcode?.Trim()),
                    p("file", SqlDbType.VarChar, saved.file_name), p("user", SqlDbType.Int, user));
                res.id = r.id;
                res.message = r.message;
                res.file_name = saved.file_name;
                if (r.id <= 0) removeFile(saved.file_name);   // not recorded (e.g. 12 photos already): do not keep the file
            }
            return results;
        }

        public DbResult delete(int id)
        {
            var r = exec("EXEC dbo.deleteItemPhoto @id", p("id", SqlDbType.Int, id));
            if (r.id <= 0) return r;
            if (r.message != "KEEP") removeFile(r.message);
            return new DbResult { id = r.id, message = "Photo deleted" };
        }

        public DbResult setMain(int id) => exec("EXEC dbo.setItemPhotoMain @id", p("id", SqlDbType.Int, id));

        private void removeFile(string file)
        {
            try
            {
                var path = iweb.getWebImagePath(file);
                if (path != null) File.Delete(path);
            }
            catch { /* a file left behind does no harm */ }
        }
    }
}
