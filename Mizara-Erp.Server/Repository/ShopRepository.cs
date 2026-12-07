using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;


namespace Mizara_Erp.Server.Repository
{
    public class ShopRepository : IShop
    {
        private DBContext db;
        public ShopRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult createOrUpdateShop(Shop shop)
        {
            var s_id = new SqlParameter("s_id", shop.s_id + "");
            var s_name = new SqlParameter("s_name", shop.s_name + "");
            var s_active_yn = new SqlParameter("s_active_yn", shop.s_active_yn + "");
            var s_cre_by = new SqlParameter("s_cre_by", shop.s_cre_by + "");
          
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.createOrUpdateShop @s_id,@s_name,@s_active_yn,@s_cre_by;",
                s_id, s_name, s_active_yn, s_cre_by).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public DbResult deleteShop(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteShop @id;", _id).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public Shop getShop(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var shop = db.Set<Shop>().FromSqlRaw("EXEC dbo.getShop @id;", _id).ToList().FirstOrDefault() ?? new Shop();
            return shop;
        }

        public List<Shop> getShops()
        {
            var shops = db.Set<Shop>().FromSqlRaw("EXEC dbo.getShops;").ToList();
            return shops;
        }
        
    }
}
