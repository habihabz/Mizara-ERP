using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Mizara_Erp.Server.Repository
{
    public class MakeRepository : IMake
    {
        private DBContext db;
        public MakeRepository(DBContext _db)
        {
            db = _db;
        }

        public List<Make> getMakes()
        {
            var makes = db.Set<Make>().FromSqlRaw("EXEC dbo.getMakes;").ToList();
            return makes;
        }

        public DbResult createOrUpdateMake(Make make)
        {
            var ma_id = new SqlParameter("ma_id", make.ma_id + "");
            var ma_name = new SqlParameter("ma_name", make.ma_name + "");
            var ma_active_yn = new SqlParameter("ma_active_yn", make.ma_active_yn + "");
            var ma_cre_by = new SqlParameter("ma_cre_by", make.ma_cre_by + "");
          
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.createOrUpdateMake @ma_id,@ma_name,@ma_active_yn,@ma_cre_by;",
                ma_id, ma_name, ma_active_yn, ma_cre_by).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public DbResult deleteMake(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteMake @id;", _id).ToList().FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public Make getMake(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var make = db.Set<Make>().FromSqlRaw("EXEC dbo.getMake @id;", _id).ToList().FirstOrDefault() ?? new Make();

            return make;
        }
              
    }
}
