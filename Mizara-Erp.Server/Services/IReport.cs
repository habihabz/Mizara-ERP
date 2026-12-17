using Mizara_Erp.Server.Models;
using System.Data;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Report SPs returning dynamic columns (ADO.NET -> DataTable).
    /// Add one method per report, e.g. <c>DataTable getSalesReport(ReportParms reportParms);</c>
    /// See docs/context/recipes.md (B. New report).
    /// </summary>
    public interface IReport
    {
        DataTable getHrDashboard(ReportParms reportParms);
        DataTable getMobileDashboard(ReportParms reportParms);
    }
}
