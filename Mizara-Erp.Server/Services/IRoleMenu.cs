using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IRoleMenu
    {
      
        DbResult createOrUpdateRoleMenu(MenuAllocation menuAllocation);
     
    }
}
