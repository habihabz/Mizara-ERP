using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class WhatsAppInviteRepository : IWhatsAppInvite
    {
        private readonly DBContext db;

        public WhatsAppInviteRepository(DBContext _db)
        {
            db = _db;
        }

        public List<WhatsAppInvite> getWhatsAppInvites()
        {
            return db.Set<WhatsAppInvite>().FromSqlRaw("EXEC dbo.getWhatsAppInvites;").ToList();
        }

        public DbResult createOrUpdateWhatsAppInvite(WhatsAppInviteInput input)
        {
            var wi_phone = new SqlParameter("wi_phone", SqlDbType.VarChar, 20) { Value = input.wi_phone ?? string.Empty };
            var wi_name = new SqlParameter("wi_name", SqlDbType.NVarChar, 150) { Value = (object?)input.wi_name ?? DBNull.Value };
            var wi_status = new SqlParameter("wi_status", SqlDbType.VarChar, 10) { Value = input.wi_status ?? "Invited" };
            var wi_user = new SqlParameter("wi_user", SqlDbType.Int) { Value = input.wi_user };
            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.createOrUpdateWhatsAppInvite @wi_phone, @wi_name, @wi_status, @wi_user;", wi_phone, wi_name, wi_status, wi_user)
                .ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteWhatsAppInvite(string phone)
        {
            var wi_phone = new SqlParameter("wi_phone", SqlDbType.VarChar, 20) { Value = phone ?? string.Empty };
            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.deleteWhatsAppInvite @wi_phone;", wi_phone)
                .ToList().FirstOrDefault() ?? new DbResult();
        }
    }
}
