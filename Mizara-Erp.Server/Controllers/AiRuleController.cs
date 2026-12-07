using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class AiRuleController : ControllerBase
    {
        private readonly ILogger<AiRuleController> ilogger;
        private readonly IUser iuser;
        private readonly IAiRule iaiRule;

        public AiRuleController(ILogger<AiRuleController> ilogger, IUser iuser, IAiRule iaiRule)
        {
            this.ilogger = ilogger;
            this.iuser = iuser;
            this.iaiRule = iaiRule;
        }

        // GET ALL RULES
        [HttpPost("getAiRules")]
        public List<AiRule> getAiRules()
        {
            return iaiRule.getAiRules();
        }

        // GET ONE RULE
        [HttpPost("getAiRule")]
        public AiRule getAiRule([FromBody] int id)
        {
            return iaiRule.getAiRule(id);
        }

        // DELETE RULE
        [HttpPost("deleteAiRule")]
        public DbResult deleteAiRule([FromBody] int id)
        {
            return iaiRule.deleteAiRule(id);
        }

        // CREATE OR UPDATE RULE
        [HttpPost("createOrUpdateAiRule")]
        public DbResult createOrUpdateAiRule([FromBody] AiRule rule)
        {
            return iaiRule.createOrUpdateAiRule(rule);
        }
    }
}
