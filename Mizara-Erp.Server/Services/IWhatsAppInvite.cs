using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IWhatsAppInvite
    {
        List<WhatsAppInvite> getWhatsAppInvites();
        DbResult createOrUpdateWhatsAppInvite(WhatsAppInviteInput input);
        DbResult deleteWhatsAppInvite(string phone);
    }
}
