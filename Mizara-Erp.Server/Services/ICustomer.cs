using Mizara_Erp.Server.Models;
using System.Data;

namespace Mizara_Erp.Server.Services
{
    public interface ICustomer
    {
        DbResult createOrUpdateCustomer(Customer customer);
        DbResult deleteCustomer(int id);
        Customer getCustomer(int id);
        DataTable getCustomerList();
        List<Customer> getCustomers();
    }

}
