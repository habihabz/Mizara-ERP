using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class CountryCodeController : ControllerBase
    {
        private readonly ILogger<CountryCodeController> logger;
        private readonly IUser iuser;
        private readonly ICountryCode icountryCode;

        public CountryCodeController(ILogger<CountryCodeController> _logger, IUser _iuser, ICountryCode _icountryCode)
        {
            logger = _logger;
            iuser = _iuser;
            icountryCode = _icountryCode;
        }

        [HttpPost("getCountryCodes")]
        [Authorize]
        public List<CountryCode> getCountryCodes()
        {
            List<CountryCode> countryCodes = new List<CountryCode>();
            countryCodes = icountryCode.getCountryCodes().ToList();
            return countryCodes;
        }

        [HttpPost("deleteCountryCode")]
        [Authorize]
        public DbResult deleteCountryCode([FromBody] int id)
        {
            DbResult dbResult = new DbResult();
            dbResult = icountryCode.deleteCountryCode(id);
            return dbResult;
        }

        [HttpPost("getCountryCode")]
        [Authorize]
        public CountryCode getCountryCode([FromBody] int id)
        {
            CountryCode countryCode = new CountryCode();
            countryCode = icountryCode.getCountryCode(id);
            return countryCode;
        }

        [HttpPost("createOrUpdateCountryCode")]
        [Authorize]
        public DbResult createOrUpdateCountryCode([FromBody] CountryCode countryCode)
        {
            DbResult dbResult = new DbResult();
            dbResult = icountryCode.createOrUpdateCountryCode(countryCode);
            return dbResult;
        }

    }
}
