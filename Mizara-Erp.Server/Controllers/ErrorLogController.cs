using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class ErrorLogController : ControllerBase
    {
        private readonly ILogger<ErrorLogController> logger;
        private readonly IUser iuser;
        private readonly IErrorLog ierrorlog;

        public ErrorLogController(ILogger<ErrorLogController> _logger,IUser _iuser,IErrorLog _ierrorlog)
        {
            logger = _logger;
            iuser = _iuser;
            ierrorlog = _ierrorlog;

        }
        [HttpPost("getErrorLogs")]
        [Authorize]
        public List<ErrorLog> getErrorLogs([FromBody] RequestParams requestParams)
        {
            List<ErrorLog> errorlogs =new List<ErrorLog>();
            errorlogs = ierrorlog.getErrorLogs(requestParams);
            return errorlogs;
        }
        [HttpPost("deleteErrorLog")]
        [Authorize]
        public DbResult deleteErrorLog([FromBody] int id)
        {
            DbResult dbResult=new DbResult();
            dbResult = ierrorlog.deleteErrorLog(id);
            return dbResult;
        }

        [HttpPost("getErrorLog")]
        [Authorize]
        public ErrorLog getErrorLog([FromBody] int id)
        {
            ErrorLog errorlog = new ErrorLog();
            errorlog = ierrorlog.getErrorLog(id);
            return errorlog;
        }
        [HttpPost("createOrUpdateErrorLog")]
       // [Authorize]
        public DbResult createOrUpdateErrorLog([FromBody] ErrorLog errorlog)
        {
            DbResult dbResult = new DbResult();
            dbResult = ierrorlog.createOrUpdateErrorLog(errorlog);
            return dbResult;
        }


    }
}
