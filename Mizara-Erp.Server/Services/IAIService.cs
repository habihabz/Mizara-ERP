using Mizara_Erp.Server.Models;
using System.Data;

namespace Mizara_Erp.Server.Services
{
    public interface IAIService
    {
        DataTable ExecuteDynamicQuery(string aiSql);
        List<ProcedureInfo> getProcedures();
        ProcedureInfo getProcedure(string pi_name);
        List<TableColumnInfo> getTableInformations();
        Task<string> CallOpenAI_Sql(string prompt);
        Task<object?> CallOpenAI_Visual(string userMessage, DataTable data);
        Task<bool> IsErpIntent(string message);
        Task<string> CallOpenAI_Normal(string message);
        string CleanSql(string? sql);

    }
}
