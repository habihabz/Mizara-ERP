namespace Mizara_Erp.Server.Services
{
    public interface IMail
    {
        void sendMail(string to, string subject, string body);
    }
}
