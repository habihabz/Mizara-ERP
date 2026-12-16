using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IEmployee
    {
        DbResult createOrUpdateEmployee(Employee employee);
        DbResult deleteEmployee(int id);
        Employee getEmployee(int id);
        List<Employee> getEmployees();
    }
}
