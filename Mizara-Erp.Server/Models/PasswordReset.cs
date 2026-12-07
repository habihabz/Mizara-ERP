using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class PasswordResetParms
    {
        public string username { get; set; } = string.Empty;
        public string code { get; set; } = string.Empty;
        public string password { get; set; } = string.Empty;
        public string email { get; set; } = string.Empty;
    }

    public class PasswordResetResult
    {
        [Key]
        public int id { get; set; }
        public string message { get; set; } = string.Empty;
        public string email { get; set; } = string.Empty;
        public string name { get; set; } = string.Empty;
    }

    public class UsernameReminder
    {
        [Key]
        public int id { get; set; }
        public string username { get; set; } = string.Empty;
        public string name { get; set; } = string.Empty;
    }
}
