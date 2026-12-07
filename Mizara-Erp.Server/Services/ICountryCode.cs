using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface ICountryCode
    {
        DbResult createOrUpdateCountryCode(CountryCode countryCode);
        DbResult deleteCountryCode(int id);
        CountryCode getCountryCode(int id);
        List<CountryCode> getCountryCodes();
    }
}
