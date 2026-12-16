using Google.Apis.Auth;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// Online-shop customer accounts (shop.mizarafancy.com/api/Store/account/...): register / sign in with username or email
    /// + password, or Google; profile; password; delivery addresses.
    /// The session is an HttpOnly, Secure, SameSite=Lax cookie (CustomerAuth) — not the staff JWT, which it can never replace.
    /// Every request re-reads the customer, so blocking an account or changing the password signs it out at once.
    /// </summary>
    [Route("api/Store/account")]
    [ApiController]
    [AllowAnonymous]
    [EnableRateLimiting("store")]
    public class StoreAccountController : ControllerBase
    {
        private readonly IStoreAccount iacc;
        private readonly CustomerAuth auth;
        private readonly ILogger<StoreAccountController> logger;

        private static readonly Regex UsernameRx = new(@"^[a-z0-9._]{3,30}$", RegexOptions.Compiled);
        private static readonly Regex EmailRx = new(@"^[^@\s]{1,64}@[^@\s]+\.[a-z]{2,}$", RegexOptions.Compiled | RegexOptions.IgnoreCase);
        private static readonly Regex PhoneRx = new(@"^\+?[0-9 \-]{8,16}$", RegexOptions.Compiled);

        public StoreAccountController(IStoreAccount _iacc, CustomerAuth _auth, ILogger<StoreAccountController> _logger)
        {
            iacc = _iacc;
            auth = _auth;
            logger = _logger;
        }

        // ───────── helpers ─────────
        private void noStore() => Response.Headers.CacheControl = "no-store";

        private void setSession(int id, int version)
        {
            Response.Cookies.Append(CustomerAuth.CookieName, auth.IssueToken(id, version), new CookieOptions
            {
                HttpOnly = true,
                Secure = true,
                SameSite = SameSiteMode.Lax,
                Path = "/api/Store",
                MaxAge = CustomerAuth.Lifetime,
                IsEssential = true,
            });
        }

        private void clearSession() =>
            Response.Cookies.Delete(CustomerAuth.CookieName, new CookieOptions { Path = "/api/Store", Secure = true, HttpOnly = true, SameSite = SameSiteMode.Lax });

        /// <summary>The signed-in, active customer whose token version still matches, else null.</summary>
        private Dictionary<string, object?>? current()
        {
            var t = auth.ReadToken(Request.Cookies[CustomerAuth.CookieName]);
            if (t == null) return null;
            var c = iacc.getCustomer(t.Value.id);
            if (c == null || c["sc_active_yn"]?.ToString() != "Y" || Convert.ToInt32(c["sc_token_version"]) != t.Value.ver) return null;
            return c;
        }

        private static object profile(Dictionary<string, object?> c) => new
        {
            id = c["sc_id"],
            name = c["sc_name"],
            username = c["sc_username"],
            email = c["sc_email"],
            email_verified = c["sc_email_verified_yn"]?.ToString() == "Y",
            phone = c["sc_phone"],
            picture = c["sc_picture"],
            has_password = c["sc_has_password"]?.ToString() == "Y",
            google = c["sc_google_linked"]?.ToString() == "Y",
        };

        private IActionResult fail(string message) => Ok(new { ok = false, message });

        private static string? clean(string? s, int max) { var t = (s ?? "").Trim(); return t.Length == 0 ? null : (t.Length > max ? t[..max] : t); }

        private static string? passwordProblem(string? pw) =>
            string.IsNullOrEmpty(pw) || pw.Length < 8 ? "Use at least 8 characters for your password"
            : pw.Length > 100 ? "Password is too long"
            : !(pw.Any(char.IsLetter) && pw.Any(ch => !char.IsLetter(ch))) ? "Use letters and at least one number or symbol"
            : null;

        // ───────── public ─────────
        /// <summary>Settings the sign-in page needs (Google client ID is public by design).</summary>
        [HttpGet("config")]
        public IActionResult config()
        {
            Response.Headers.CacheControl = "public, max-age=300";
            return Ok(new { googleClientId = iacc.getConstant("SHOP_GOOGLE_CLIENT_ID") });
        }

        [HttpGet("me")]
        public IActionResult me()
        {
            noStore();
            var c = current();
            if (c == null && Request.Cookies.ContainsKey(CustomerAuth.CookieName)) clearSession();
            return Ok(new { customer = c == null ? null : profile(c) });
        }

        public class RegisterRequest { public string? name { get; set; } public string? username { get; set; } public string? email { get; set; } public string? phone { get; set; } public string? password { get; set; } }

        [HttpPost("register")]
        [EnableRateLimiting("auth")]
        public IActionResult register([FromBody] RegisterRequest r)
        {
            noStore();
            var name = clean(r.name, 100);
            var username = clean(r.username, 30)?.ToLowerInvariant();
            var email = clean(r.email, 150)?.ToLowerInvariant();
            var phone = clean(r.phone, 20);
            if (name == null) return fail("Please enter your name");
            if (username == null && email == null) return fail("Enter a username or an email address");
            if (username != null && !UsernameRx.IsMatch(username)) return fail("Username: 3–30 letters, numbers, dots or underscores");
            if (email != null && !EmailRx.IsMatch(email)) return fail("Please enter a valid email address");
            if (phone != null && !PhoneRx.IsMatch(phone)) return fail("Please enter a valid mobile number");
            var pwErr = passwordProblem(r.password);
            if (pwErr != null) return fail(pwErr);

            var res = iacc.register(name, username, email, phone, CustomerAuth.HashPassword(r.password!));
            if (res.id <= 0) return fail(res.message);
            setSession(res.id, 1);
            return Ok(new { ok = true, customer = profile(iacc.getCustomer(res.id)!) });
        }

        public class LoginRequest { public string? login { get; set; } public string? password { get; set; } }

        [HttpPost("login")]
        [EnableRateLimiting("auth")]
        public IActionResult login([FromBody] LoginRequest r)
        {
            noStore();
            var login = clean(r.login, 150)?.ToLowerInvariant();
            if (login == null || string.IsNullOrEmpty(r.password) || r.password.Length > 100) return fail("Enter your username or email and password");
            var row = iacc.getCustomerForLogin(login);
            const string wrong = "Wrong username / email or password";
            if (row == null) { CustomerAuth.BurnTime(r.password); return fail(wrong); }
            var id = Convert.ToInt32(row["sc_id"]);
            if (row["sc_locked_yn"]?.ToString() == "Y") return fail("Too many wrong attempts. Please try again in 15 minutes.");
            var hash = row["sc_password_hash"]?.ToString();
            if (string.IsNullOrEmpty(hash)) { CustomerAuth.BurnTime(r.password); return fail("This account signs in with Google. Use “Continue with Google”."); }
            if (!CustomerAuth.VerifyPassword(r.password, hash)) { iacc.recordLogin(id, false); return fail(wrong); }
            if (row["sc_active_yn"]?.ToString() != "Y") return fail("This account is blocked. Please contact the shop.");
            iacc.recordLogin(id, true);
            setSession(id, Convert.ToInt32(row["sc_token_version"]));
            return Ok(new { ok = true, customer = profile(iacc.getCustomer(id)!) });
        }

        public class GoogleRequest { public string? credential { get; set; } }

        /// <summary>Google Identity Services ID token → verified against Google's keys and our client ID.</summary>
        [HttpPost("google")]
        [EnableRateLimiting("auth")]
        public async Task<IActionResult> google([FromBody] GoogleRequest r)
        {
            noStore();
            var clientId = iacc.getConstant("SHOP_GOOGLE_CLIENT_ID");
            if (string.IsNullOrEmpty(clientId)) return fail("Google sign-in is not set up yet");
            if (string.IsNullOrEmpty(r.credential) || r.credential.Length > 4096) return fail("Google sign-in failed");
            GoogleJsonWebSignature.Payload payload;
            try
            {
                payload = await GoogleJsonWebSignature.ValidateAsync(r.credential, new GoogleJsonWebSignature.ValidationSettings { Audience = new[] { clientId } });
            }
            catch (InvalidJwtException ex)
            {
                logger.LogWarning("Google token rejected: {Message}", ex.Message);
                return fail("Google sign-in failed. Please try again.");
            }
            var pic = payload.Picture != null && payload.Picture.StartsWith("https://", StringComparison.Ordinal) && payload.Picture.Length <= 400 ? payload.Picture : null;
            var res = iacc.googleLogin(payload.Subject, payload.Email, payload.EmailVerified, clean(payload.Name, 100), pic);
            if (res.id <= 0) return fail(res.message);
            var c = iacc.getCustomer(res.id)!;
            setSession(res.id, Convert.ToInt32(c["sc_token_version"]));
            return Ok(new { ok = true, customer = profile(c) });
        }

        [HttpPost("logout")]
        public IActionResult logout()
        {
            noStore();
            clearSession();
            return Ok(new { ok = true });
        }

        // ───────── signed in ─────────
        public class ProfileRequest { public string? name { get; set; } public string? username { get; set; } public string? email { get; set; } public string? phone { get; set; } }

        [HttpPost("updateProfile")]
        public IActionResult updateProfile([FromBody] ProfileRequest r)
        {
            noStore();
            var c = current();
            if (c == null) return Unauthorized();
            var username = clean(r.username, 30)?.ToLowerInvariant();
            var email = clean(r.email, 150)?.ToLowerInvariant();
            var phone = clean(r.phone, 20);
            if (username != null && !UsernameRx.IsMatch(username)) return fail("Username: 3–30 letters, numbers, dots or underscores");
            if (email != null && !EmailRx.IsMatch(email)) return fail("Please enter a valid email address");
            if (phone != null && !PhoneRx.IsMatch(phone)) return fail("Please enter a valid mobile number");
            var id = Convert.ToInt32(c["sc_id"]);
            var res = iacc.updateCustomer(id, JsonSerializer.Serialize(new { sc_name = clean(r.name, 100), sc_username = username, sc_email = email, sc_phone = phone }));
            if (res.id <= 0) return fail(res.message);
            return Ok(new { ok = true, customer = profile(iacc.getCustomer(id)!) });
        }

        public class PasswordRequest { public string? current { get; set; } public string? password { get; set; } }

        /// <summary>Change the password (current one required), or set a first password on a Google account.</summary>
        [HttpPost("changePassword")]
        [EnableRateLimiting("auth")]
        public IActionResult changePassword([FromBody] PasswordRequest r)
        {
            noStore();
            var c = current();
            if (c == null) return Unauthorized();
            var id = Convert.ToInt32(c["sc_id"]);
            var old = iacc.getPasswordHash(id);
            if (!string.IsNullOrEmpty(old) && !CustomerAuth.VerifyPassword(r.current ?? "", old)) return fail("Your current password is not correct");
            if (c["sc_username"] == null && c["sc_email"] == null) return fail("Add a username or email to your profile first");
            var pwErr = passwordProblem(r.password);
            if (pwErr != null) return fail(pwErr);
            iacc.setPassword(id, CustomerAuth.HashPassword(r.password!));
            var fresh = iacc.getCustomer(id)!;
            setSession(id, Convert.ToInt32(fresh["sc_token_version"]));   // this device stays signed in, others are signed out
            return Ok(new { ok = true, customer = profile(fresh) });
        }

        [HttpGet("addresses")]
        public IActionResult addresses()
        {
            noStore();
            var c = current();
            if (c == null) return Unauthorized();
            return Ok(iacc.getAddresses(Convert.ToInt32(c["sc_id"])));
        }

        [HttpPost("saveAddress")]
        [RequestSizeLimit(8 * 1024)]
        public IActionResult saveAddress([FromBody] JsonElement item)
        {
            noStore();
            var c = current();
            if (c == null) return Unauthorized();
            if (item.ValueKind != JsonValueKind.Object) return fail("Invalid data");
            var res = iacc.saveAddress(Convert.ToInt32(c["sc_id"]), item.GetRawText());
            return res.id > 0 ? Ok(new { ok = true, id = res.id }) : fail(res.message);
        }

        public class IdRequest { public int id { get; set; } }

        [HttpPost("deleteAddress")]
        public IActionResult deleteAddress([FromBody] IdRequest r)
        {
            noStore();
            var c = current();
            if (c == null) return Unauthorized();
            var res = iacc.deleteAddress(Convert.ToInt32(c["sc_id"]), r.id);
            return res.id > 0 ? Ok(new { ok = true }) : fail(res.message);
        }
    }
}
