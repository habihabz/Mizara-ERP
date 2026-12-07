using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;


namespace Mizara_Erp.Server.Repository
{
    public class LoginRepository : ILogin
    {
        private DBContext db;
        public LoginRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult getlogin(string username, string password)
        {
            var _username = new SqlParameter("username", username + "");
            var _Password = new SqlParameter("password", password + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.getlogin @username,@password;", _username, _Password).ToList().FirstOrDefault() ?? new DbResult();

            return dbresult;
        }


        public PasswordResetResult sendPasswordResetCode(PasswordResetParms passwordResetParms)
        {
            var username = new SqlParameter("username", passwordResetParms.username + "");
            var code = new SqlParameter("code", passwordResetParms.code + "");
            var result = db.Set<PasswordResetResult>().FromSqlRaw("EXEC dbo.sendPasswordResetCode @username,@code;", username, code).ToList().FirstOrDefault() ?? new PasswordResetResult();
            return result;
        }

        public DbResult verifyPasswordResetCode(PasswordResetParms passwordResetParms)
        {
            var username = new SqlParameter("username", passwordResetParms.username + "");
            var code = new SqlParameter("code", passwordResetParms.code + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.verifyPasswordResetCode @username,@code;", username, code).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public DbResult resetPassword(PasswordResetParms passwordResetParms)
        {
            var username = new SqlParameter("username", passwordResetParms.username + "");
            var code = new SqlParameter("code", passwordResetParms.code + "");
            var password = new SqlParameter("password", passwordResetParms.password + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.resetPassword @username,@code,@password;", username, code, password).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public List<UsernameReminder> sendUsernameReminder(PasswordResetParms passwordResetParms)
        {
            var email = new SqlParameter("email", passwordResetParms.email + "");
            var users = db.Set<UsernameReminder>().FromSqlRaw("EXEC dbo.sendUsernameReminder @email;", email).ToList();
            return users;
        }
    }
}
