using Mizara_Erp.Server.Models;
using System.Data;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Report SPs returning dynamic columns (ADO.NET -> DataTable).
    /// Add one method per report, e.g. <c>DataTable getSalesReport(ReportParms reportParms);</c>
    /// See docs/PROJECT_CONTEXT.md §8 (New Feature Recipe).
    /// </summary>
    public interface IReport
    {
    }
}
