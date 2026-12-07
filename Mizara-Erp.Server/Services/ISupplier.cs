using Mizara_Erp.Server.Models;
using System.Data;

namespace Mizara_Erp.Server.Services
{
    public interface ISupplier
    {
        DbResult createOrUpdateSupplier(Supplier supplier);
        DbResult deleteSupplier(int id);
        Supplier getSupplier(int id);
        DataTable getSupplierList();
        List<Supplier> getSuppliers();
    }
}
