using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IQbizo
    {
        QbizoStatus getStatus();
        bool hasAccess(string username);
        Task<QbizoResult> runReport(QbizoReportRequest request, CancellationToken ct);
    }
}
