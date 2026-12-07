using Mizara_Erp.Server.Models;
using static System.Runtime.InteropServices.Marshalling.IIUnknownCacheStrategy;

namespace Mizara_Erp.Server.Services
{
    public interface ITableDetail
    {
        DbResult createOrUpdateTableDetail(TableDetail tableDetail);
        DbResult deleteTableDetail(int id);
        TableDetail getTableDetail(int id);
        List<TableDetail> getTableDetails(int id);
        TableRemark getTableRemark(int id);
        List<TableRemark> getTableRemarks();
        DbResult updateColumnRemarks(TableDetail tableDetail);
        DbResult updateTableRemark(TableRemark tableRemark);
    }
}
