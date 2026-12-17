using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Login
    {

        [Display(Name = "Username")]
        public string? username { get; set; } = string.Empty;

        [Display(Name = "Password")]
        public string? password { get; set; } = string.Empty;

        // Staff apps: true = also return a refresh token ("remember me", see create_refresh_tokens.sql)
        public bool remember { get; set; }

        // Optional device label stored with the session (e.g. "Android", "Windows")
        public string? device { get; set; }
    }
}
