using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    /// <summary>getMobileRoleMenus row: a staff-app screen and whether the role has it.</summary>
    public class MobileRoleMenu
    {
        [Key]
        public int mm_id { get; set; }
        public string mm_key { get; set; } = "";
        public string mm_name { get; set; } = "";
        public string? mm_description { get; set; }
        public string? mm_icon { get; set; }
        public string mm_active_yn { get; set; } = "Y";
        public string allocated_yn { get; set; } = "N";
        public int sort { get; set; }
        public string home_yn { get; set; } = "Y";
    }

    /// <summary>getMyMobileMenus row: a screen the signed-in user may open, in home-page order.</summary>
    public class MyMobileMenu
    {
        [Key]
        public string mm_key { get; set; } = "";
        public string mm_name { get; set; } = "";
        public int sort { get; set; }
        public string home_yn { get; set; } = "Y";
    }

    public class MobileRoleMenuItem
    {
        public int mm_id { get; set; }
        public int sort { get; set; }
        public string home_yn { get; set; } = "Y";
    }

    public class MobileRoleMenuSave
    {
        public int role { get; set; }
        public List<MobileRoleMenuItem> menus { get; set; } = new();
        public int user { get; set; }
    }

    public class MobileMenuAccess
    {
        [Key]
        public string allowed { get; set; } = "N";
    }
}
