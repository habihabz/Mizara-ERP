using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    /// <summary>Result of useRefreshToken: id = user id (0 = refused), message, username.</summary>
    public class RefreshTokenResult
    {
        [Key]
        public int id { get; set; }
        public string message { get; set; } = string.Empty;
        public string? username { get; set; }
    }

    /// <summary>Body of POST api/Login/refreshToken and api/Login/logout.</summary>
    public class RefreshTokenRequest
    {
        public string? refreshToken { get; set; }
        public string? device { get; set; }
    }
}
