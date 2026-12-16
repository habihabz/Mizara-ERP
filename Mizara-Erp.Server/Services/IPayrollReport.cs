using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IPayrollReport
    {
        List<PayrollReport> getPayrollReport(PayrollFilter filter);
    }
}
