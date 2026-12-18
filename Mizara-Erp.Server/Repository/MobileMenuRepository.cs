using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Data;
using System.Text.Json;

namespace Mizara_Erp.Server.Repository
{
    /// <summary>Which staff-app screens each role sees (MobileMenus / MobileRoleMenu, db/create_mobile_menus.sql).</summary>
    public class MobileMenuRepository : IMobileMenu
    {
        private readonly DBContext db;
        private readonly IMemoryCache cache;
        private static readonly TimeSpan CacheFor = TimeSpan.FromMinutes(1);
        /// <summary>Bumped on every save so cached access answers are dropped at once.</summary>
        private static int version;

        public MobileMenuRepository(DBContext _db, IMemoryCache _cache)
        {
            db = _db;
            cache = _cache;
        }

        public List<MobileRoleMenu> getMobileRoleMenus(int role) =>
            db.Set<MobileRoleMenu>().FromSqlRaw("EXEC dbo.getMobileRoleMenus @role", new SqlParameter("role", role)).ToList();

        public DbResult saveMobileRoleMenus(MobileRoleMenuSave s)
        {
            var json = JsonSerializer.Serialize(s.menus ?? new());
            var r = db.Set<DbResult>().FromSqlRaw("EXEC dbo.saveMobileRoleMenus @role, @json, @user",
                new SqlParameter("role", s.role),
                new SqlParameter("json", SqlDbType.NVarChar, -1) { Value = json },
                new SqlParameter("user", s.user)).ToList().FirstOrDefault() ?? new DbResult { message = "No result" };
            Interlocked.Increment(ref version);
            return r;
        }

        public List<MyMobileMenu> getMyMobileMenus(string username) =>
            db.Set<MyMobileMenu>().FromSqlRaw("EXEC dbo.getMyMobileMenus @username",
                new SqlParameter("username", SqlDbType.NVarChar, 100) { Value = username ?? "" }).ToList();

        public bool hasMobileMenu(string username, params string[] keys)
        {
            if (string.IsNullOrWhiteSpace(username) || keys.Length == 0) return false;
            var k = string.Join(",", keys);
            var key = $"mobilemenu|{version}|{username.ToUpperInvariant()}|{k}";
            if (cache.TryGetValue(key, out bool hit)) return hit;
            var ok = db.Set<MobileMenuAccess>().FromSqlRaw("EXEC dbo.checkMobileMenu @username, @keys",
                new SqlParameter("username", SqlDbType.NVarChar, 100) { Value = username },
                new SqlParameter("keys", SqlDbType.VarChar, 500) { Value = k }).ToList().FirstOrDefault()?.allowed == "Y";
            cache.Set(key, ok, CacheFor);
            return ok;
        }
    }
}
