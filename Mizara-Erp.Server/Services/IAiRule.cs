using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IAiRule
    {
        DbResult createOrUpdateAiRule(AiRule rule);
        DbResult deleteAiRule(int id);
        AiRule getAiRule(int id);
        List<AiRule> getAiRules();
    }
}
