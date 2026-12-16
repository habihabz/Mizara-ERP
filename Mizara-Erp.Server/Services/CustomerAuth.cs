using Microsoft.IdentityModel.Tokens;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Online-shop customer sign-in helpers (singleton).
    /// Tokens are signed with a key DERIVED from Jwt:Key (HMAC with a fixed label), so a customer token can never pass the
    /// ERP's staff JWT validation, and carry issuer/audience "mizara-shop"/"shop-customer". They travel only in the HttpOnly
    /// cookie <see cref="CookieName"/> (path /api/Store) — never readable by page scripts.
    /// Passwords: PBKDF2-SHA256, 310 000 iterations, 16-byte salt, stored as "pbkdf2$sha256$iter$salt$hash".
    /// </summary>
    public class CustomerAuth
    {
        public const string CookieName = "mz_c";
        public static readonly TimeSpan Lifetime = TimeSpan.FromDays(30);
        private const string Issuer = "mizara-shop";
        private const string Audience = "shop-customer";
        private const int Iterations = 310_000;
        private readonly SymmetricSecurityKey key;

        public CustomerAuth(IConfiguration config)
        {
            var staffKey = config["Jwt:Key"];
            if (string.IsNullOrEmpty(staffKey)) throw new InvalidOperationException("Jwt:Key is not configured");
            using var h = new HMACSHA256(Encoding.UTF8.GetBytes(staffKey));
            key = new SymmetricSecurityKey(h.ComputeHash(Encoding.UTF8.GetBytes("mizara-shop-customer-token-v1")));
        }

        public string IssueToken(int customerId, int tokenVersion)
        {
            var handler = new JwtSecurityTokenHandler();
            return handler.CreateEncodedJwt(new SecurityTokenDescriptor
            {
                Subject = new ClaimsIdentity(new[] { new Claim("cid", customerId.ToString()), new Claim("ver", tokenVersion.ToString()) }),
                Issuer = Issuer,
                Audience = Audience,
                Expires = DateTime.UtcNow.Add(Lifetime),
                SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.HmacSha256),
            });
        }

        /// <summary>(customer id, token version) or null when missing / invalid / expired.</summary>
        public (int id, int ver)? ReadToken(string? token)
        {
            if (string.IsNullOrEmpty(token) || token.Length > 2000) return null;
            try
            {
                var principal = new JwtSecurityTokenHandler { MapInboundClaims = false }.ValidateToken(token, new TokenValidationParameters
                {
                    ValidateIssuerSigningKey = true,
                    IssuerSigningKey = key,
                    ValidIssuer = Issuer,
                    ValidAudience = Audience,
                    ValidateLifetime = true,
                    ClockSkew = TimeSpan.FromMinutes(1),
                    ValidAlgorithms = new[] { SecurityAlgorithms.HmacSha256 },
                }, out _);
                if (int.TryParse(principal.FindFirst("cid")?.Value, out var id) && int.TryParse(principal.FindFirst("ver")?.Value, out var ver))
                    return (id, ver);
            }
            catch { /* invalid token */ }
            return null;
        }

        public static string HashPassword(string password)
        {
            var salt = RandomNumberGenerator.GetBytes(16);
            var hash = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, HashAlgorithmName.SHA256, 32);
            return $"pbkdf2$sha256${Iterations}${Convert.ToBase64String(salt)}${Convert.ToBase64String(hash)}";
        }

        public static bool VerifyPassword(string password, string? stored)
        {
            if (string.IsNullOrEmpty(stored)) return false;
            var p = stored.Split('$');
            if (p.Length != 5 || p[0] != "pbkdf2" || p[1] != "sha256" || !int.TryParse(p[2], out var iter)) return false;
            try
            {
                var salt = Convert.FromBase64String(p[3]);
                var expected = Convert.FromBase64String(p[4]);
                var actual = Rfc2898DeriveBytes.Pbkdf2(password, salt, iter, HashAlgorithmName.SHA256, expected.Length);
                return CryptographicOperations.FixedTimeEquals(actual, expected);
            }
            catch { return false; }
        }

        /// <summary>Same cost as a real check, so "no such user" and "wrong password" take equally long.</summary>
        public static void BurnTime(string password) =>
            Rfc2898DeriveBytes.Pbkdf2(password, new byte[16], Iterations, HashAlgorithmName.SHA256, 32);
    }
}
