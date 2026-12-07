namespace Mizara_Erp.Server.Services
{
    public interface IJwtAuthManager
    {
        string GenerateToken(string username);
    }
}
