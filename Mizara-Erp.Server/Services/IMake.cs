using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IMake
    {
        DbResult createOrUpdateMake(Make make);
        DbResult deleteMake(int id);
        Make getMake(int id);
        public List<Make> getMakes();
    }
}
