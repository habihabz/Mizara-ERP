using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IMobileMenu
    {
        List<MobileRoleMenu> getMobileRoleMenus(int role);
        DbResult saveMobileRoleMenus(MobileRoleMenuSave save);
        List<MyMobileMenu> getMyMobileMenus(string username);
        /// <summary>True when the user is an admin or their role has any of the screen keys (cached for a minute).</summary>
        bool hasMobileMenu(string username, params string[] keys);
    }
}
