using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Repository;
using Mizara_Erp.Server.Services;
using ExcelDataReader.Log;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;
using System.Net;
using System.Runtime.CompilerServices;
using System.Security.Cryptography;
using Microsoft.AspNetCore.RateLimiting;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class LoginController : ControllerBase
    {
        private readonly ILogger<LoginController> _logger;
        private readonly IUser _iusers;
        private readonly ILogin _ilogin;
        private readonly IMail _imail;
        private readonly IJwtAuthManager _jwtAuthManager;

        public LoginController(ILogger<LoginController> logger, IUser iusers, ILogin ilogin, IJwtAuthManager jwtAuthManager, IMail imail)
        {
            _logger = logger;
            _iusers = iusers;
            _ilogin = ilogin;
            _jwtAuthManager = jwtAuthManager;
            _imail = imail;
        }

        [HttpPost("getlogin")]
        public ActionResult<Credentials> GetLogin([FromBody] Login Login)
        {
            if (string.IsNullOrEmpty(Login.username)  || string.IsNullOrEmpty(Login.password))
            {
                return BadRequest(new Credentials { message = "Please Enter All Data !!" });
            }

            try
            {
                var dbResult = _ilogin.getlogin(Login.username, Login.password);
                if (dbResult.message == "Success")
                {
                    User user = _iusers.getUserByUsername(Login.username);
                    user.u_password = "";
                    var token = _jwtAuthManager.GenerateToken(  Login.username);
                    var credentials = new Credentials
                    {
                        username = Login.username,
                        token = token,
                        message = dbResult.message,
                        user = user

                    };
                    if (Login.remember)
                    {
                        var refresh = NewRefreshToken();
                        if (_ilogin.createRefreshToken(Login.username, HashToken(refresh), Login.device).id > 0)
                            credentials.refreshToken = refresh;
                    }
                    return Ok(credentials);
                }
                else
                {
                    return Unauthorized(new Credentials { username = Login.username, message = dbResult.message,user=null });
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "An error occurred while processing the login request.");
                return StatusCode(StatusCodes.Status500InternalServerError, new Credentials { message = "An error occurred while processing the request." +ex.Message});
            }
        }


        // ───────── "Remember me" (staff apps) ─────────
        // The refresh token is 32 random bytes; only its SHA-256 is stored. Each call rotates it:
        // the old one stops working, and presenting it again ends the whole session (theft check).

        private static string NewRefreshToken() =>
            Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');

        private static string HashToken(string token) =>
            Convert.ToHexString(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(token))).ToLowerInvariant();

        private static bool LooksLikeRefreshToken(string? t) => !string.IsNullOrEmpty(t) && t.Length >= 40 && t.Length <= 100;

        /// <summary>Swap a refresh token for a new JWT + new refresh token. 401 = sign in again.</summary>
        [HttpPost("refreshToken")]
        [EnableRateLimiting("auth")]
        public ActionResult<Credentials> refreshToken([FromBody] RefreshTokenRequest request)
        {
            Response.Headers.CacheControl = "no-store";
            if (!LooksLikeRefreshToken(request?.refreshToken))
                return Unauthorized(new Credentials { message = "Please sign in again", user = null });
            try
            {
                var next = NewRefreshToken();
                var result = _ilogin.useRefreshToken(HashToken(request!.refreshToken!), HashToken(next));
                if (result.id <= 0 || string.IsNullOrEmpty(result.username))
                    return Unauthorized(new Credentials { message = "Your session has ended. Please sign in again.", user = null });

                User user = _iusers.getUserByUsername(result.username);
                user.u_password = "";
                return Ok(new Credentials
                {
                    username = result.username,
                    token = _jwtAuthManager.GenerateToken(result.username),
                    refreshToken = next,
                    message = "Success",
                    user = user
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Error in refreshToken");
                return StatusCode(StatusCodes.Status500InternalServerError, new Credentials { message = "Could not renew the session", user = null });
            }
        }

        /// <summary>Sign out: ends the remembered session on the server.</summary>
        [HttpPost("logout")]
        public ActionResult logout([FromBody] RefreshTokenRequest request)
        {
            if (LooksLikeRefreshToken(request?.refreshToken))
            {
                try { _ilogin.revokeRefreshToken(HashToken(request!.refreshToken!)); }
                catch (Exception ex) { _logger.LogError(ex, "Error in logout"); }
            }
            return Ok(new { message = "Success" });
        }

        [HttpPost("sendPasswordResetCode")]
        public PasswordResetResult sendPasswordResetCode([FromBody] PasswordResetParms passwordResetParms)
        {
            PasswordResetResult result = new PasswordResetResult();
            try
            {
                passwordResetParms.code = RandomNumberGenerator.GetInt32(0, 1000000).ToString("D6");
                result = _ilogin.sendPasswordResetCode(passwordResetParms);
                if (result.message == "Success")
                {
                    string body = "Hi " + result.name + ",\n\nYour password reset code is " + passwordResetParms.code
                        + ". It is valid for 10 minutes.\n\nIf you did not ask for this, please contact IT Support.";
                    _imail.sendMail(result.email, "Mizara ERP - Password Reset Code", body);
                    result.email = maskEmail(result.email);
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, ex.Message);
                result.message = "Could not send the code. Please try again later";
                result.email = "";
            }
            result.name = "";
            return result;
        }

        [HttpPost("verifyPasswordResetCode")]
        public DbResult verifyPasswordResetCode([FromBody] PasswordResetParms passwordResetParms)
        {
            DbResult dbresult = _ilogin.verifyPasswordResetCode(passwordResetParms);
            return dbresult;
        }

        [HttpPost("resetPassword")]
        public DbResult resetPassword([FromBody] PasswordResetParms passwordResetParms)
        {
            DbResult dbresult = _ilogin.resetPassword(passwordResetParms);
            return dbresult;
        }

        private string maskEmail(string email)
        {
            int at = email.IndexOf('@');
            if (at <= 2) return email;
            return email.Substring(0, 2) + new string('*', at - 2) + email.Substring(at);
        }

        [HttpPost("sendUsernameReminder")]
        public DbResult sendUsernameReminder([FromBody] PasswordResetParms passwordResetParms)
        {
            DbResult dbresult = new DbResult();
            try
            {
                List<UsernameReminder> users = _ilogin.sendUsernameReminder(passwordResetParms);
                if (users.Count == 0)
                {
                    dbresult.message = "No Account";
                    return dbresult;
                }

                string body = "Hi,\n\n"
                    + (users.Count == 1 ? "The username linked to this email is:" : "The usernames linked to this email are:")
                    + "\n\n" + string.Join("\n", users.Select(u => u.username))
                    + "\n\nIf you did not ask for this, please contact IT Support.";
                _imail.sendMail(passwordResetParms.email.Trim(), "Mizara ERP - Your Username", body);
                dbresult.message = "Success";
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, ex.Message);
                dbresult.message = "Could not send the email. Please try again later";
            }
            return dbresult;
        }

    }
}
