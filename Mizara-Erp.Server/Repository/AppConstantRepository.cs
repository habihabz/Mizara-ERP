using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Mizara_Erp.Server.Repository
{
    public class AppConstantRepository : IAppConstant
    {
        private readonly DBContext db;

        public AppConstantRepository(DBContext _db)
        {
            db = _db;
        }

        public List<AppConstant> getConstants()
        {
            return db.Set<AppConstant>()
                .FromSqlRaw("EXEC dbo.getConstants;")
                .ToList();
        }

        public AppConstant getConstant(int id)
        {
            var _id = new SqlParameter("id", id);
            return db.Set<AppConstant>()
                .FromSqlRaw("EXEC dbo.getConstant @id;", _id)
                .ToList()
                .FirstOrDefault() ?? new AppConstant();
        }

        public AppConstant getConstantByKey(string key)
        {
            var _key = new SqlParameter("key", key ?? string.Empty);
            return db.Set<AppConstant>()
                .FromSqlRaw("EXEC dbo.getConstantByKey @key;", _key)
                .ToList()
                .FirstOrDefault() ?? new AppConstant();
        }

        public DbResult createOrUpdateConstant(AppConstant constant)
        {
            var cn_id = new SqlParameter("cn_id", constant.cn_id);
            var cn_key = new SqlParameter("cn_key", constant.cn_key ?? string.Empty);
            var cn_name = new SqlParameter("cn_name", constant.cn_name ?? string.Empty);
            var cn_value_type = new SqlParameter("cn_value_type", constant.cn_value_type ?? "Text");
            var cn_value = new SqlParameter("cn_value", (object?)constant.cn_value ?? DBNull.Value);
            var cn_description = new SqlParameter("cn_description", (object?)constant.cn_description ?? DBNull.Value);
            var cn_cre_by = new SqlParameter("cn_cre_by", constant.cn_cre_by);

            return db.Set<DbResult>()
                .FromSqlRaw(
                    "EXEC dbo.createOrUpdateConstant @cn_id, @cn_key, @cn_name, @cn_value_type, @cn_value, @cn_description, @cn_cre_by;",
                    cn_id, cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by
                )
                .ToList()
                .FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteConstant(int id)
        {
            var _id = new SqlParameter("id", id);
            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.deleteConstant @id;", _id)
                .ToList()
                .FirstOrDefault() ?? new DbResult();
        }

        public DbResult updateConstantValue(AppConstant constant)
        {
            var cn_id = new SqlParameter("cn_id", constant.cn_id);
            var cn_value = new SqlParameter("cn_value", (object?)constant.cn_value ?? DBNull.Value);
            var cn_upd_by = new SqlParameter("cn_upd_by", constant.cn_upd_by ?? constant.cn_cre_by);

            return db.Set<DbResult>()
                .FromSqlRaw(
                    "EXEC dbo.updateConstantValue @cn_id, @cn_value, @cn_upd_by;",
                    cn_id, cn_value, cn_upd_by
                )
                .ToList()
                .FirstOrDefault() ?? new DbResult();
        }
    }
}
