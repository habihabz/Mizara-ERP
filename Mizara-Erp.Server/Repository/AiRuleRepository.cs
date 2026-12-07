using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Mizara_Erp.Server.Repository
{
    public class AiRuleRepository : IAiRule
    {
        private readonly DBContext db;

        public AiRuleRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult createOrUpdateAiRule(AiRule rule)
        {
            var ar_id = new SqlParameter("ar_id", rule.ar_id);
            var ar_details = new SqlParameter("ar_details", rule.ar_details ?? "");
            var ar_active_yn = new SqlParameter("ar_active_yn", rule.ar_active_yn ?? "Y");
            var ar_cre_by = new SqlParameter("ar_cre_by", rule.ar_cre_by ?? 0);

            var dbresult = db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.createOrUpdateAiRule @ar_id, @ar_details, @ar_active_yn, @ar_cre_by;",
                ar_id, ar_details, ar_active_yn, ar_cre_by)
                .ToList()
                .FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public DbResult deleteAiRule(int id)
        {
            var ar_id = new SqlParameter("ar_id", id);

            var dbresult = db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.deleteAiRule @ar_id;", ar_id)
                .ToList()
                .FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public AiRule getAiRule(int id)
        {
            var ar_id = new SqlParameter("ar_id", id);

            var rule = db.Set<AiRule>()
                .FromSqlRaw("EXEC dbo.getAiRule @ar_id;", ar_id)
                .ToList()
                .FirstOrDefault() ?? new AiRule();

            return rule;
        }

        public List<AiRule> getAiRules()
        {
            var rules = db.Set<AiRule>()
                .FromSqlRaw("EXEC dbo.getAiRules;")
                .ToList();

            return rules;
        }
    }
}