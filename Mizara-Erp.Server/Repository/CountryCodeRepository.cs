using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Mizara_Erp.Server.Repository
{
    public class CountryCodeRepository : ICountryCode
    {
        private DBContext db;

        public CountryCodeRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult createOrUpdateCountryCode(CountryCode countryCode)
        {
            var cc_id = new SqlParameter("cc_id", countryCode.cc_id + "");
            var cc_name = new SqlParameter("cc_name", countryCode.cc_name ?? string.Empty);
            var cc_code = new SqlParameter("cc_code", countryCode.cc_code ?? string.Empty);
            var cc_cre_by = new SqlParameter("cc_cre_by", countryCode.cc_cre_by + "");

            var dbresult = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateCountryCode @cc_id, @cc_name, @cc_code, @cc_cre_by;",
                cc_id, cc_name, cc_code, cc_cre_by
            ).ToList().FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public DbResult deleteCountryCode(int id)
        {
            var _id = new SqlParameter("id", id + "");

            var dbresult = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.deleteCountryCode @id;", _id
            ).ToList().FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public CountryCode getCountryCode(int id)
        {
            var _id = new SqlParameter("id", id + "");

            var countryCode = db.Set<CountryCode>().FromSqlRaw(
                "EXEC dbo.getCountryCode @id;", _id
            ).ToList().FirstOrDefault() ?? new CountryCode();

            return countryCode;
        }

        public List<CountryCode> getCountryCodes()
        {
            var countryCodes = db.Set<CountryCode>().FromSqlRaw(
               "EXEC dbo.getCountryCodes;"
           ).ToList();

            return countryCodes;
        }

    }

}
