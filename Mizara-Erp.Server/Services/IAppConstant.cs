using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IAppConstant
    {
        List<AppConstant> getConstants();
        AppConstant getConstant(int id);
        AppConstant getConstantByKey(string key);
        DbResult createOrUpdateConstant(AppConstant constant);
        DbResult updateConstantValue(AppConstant constant);
        DbResult deleteConstant(int id);
    }
}
