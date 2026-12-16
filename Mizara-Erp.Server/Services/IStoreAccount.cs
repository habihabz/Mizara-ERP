using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Online-shop customer accounts and addresses (db/create_shop_customers.sql). Rows are column -> value.</summary>
    public interface IStoreAccount
    {
        Dictionary<string, object?>? getCustomer(int id);
        Dictionary<string, object?>? getCustomerForLogin(string login);
        void recordLogin(int id, bool ok);
        DbResult register(string name, string? username, string? email, string? phone, string passwordHash);
        DbResult googleLogin(string sub, string? email, bool emailVerified, string? name, string? picture);
        DbResult updateCustomer(int id, string json);
        string? getPasswordHash(int id);
        DbResult setPassword(int id, string hash);

        List<Dictionary<string, object?>> getAddresses(int customer);
        DbResult saveAddress(int customer, string json);
        DbResult deleteAddress(int customer, int id);

        string getConstant(string key);

        // ERP (staff) side
        List<Dictionary<string, object?>> getShopCustomers(string search);
        DbResult setShopCustomerActive(int id, bool active);
    }
}
