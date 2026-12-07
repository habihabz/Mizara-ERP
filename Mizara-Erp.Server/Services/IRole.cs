using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IRole
    {
        DbResult createOrUpdateRole(Role role);
        DbResult deleteRole(int id);
        Role getRole(int id);
        public IEnumerable<Role> getRoles();
    }
}
