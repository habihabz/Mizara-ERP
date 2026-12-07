using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface ILogin
    {
        DbResult getlogin(string username, string password);

        PasswordResetResult sendPasswordResetCode(PasswordResetParms passwordResetParms);
        DbResult verifyPasswordResetCode(PasswordResetParms passwordResetParms);
        DbResult resetPassword(PasswordResetParms passwordResetParms);

        List<UsernameReminder> sendUsernameReminder(PasswordResetParms passwordResetParms);

    }
}
