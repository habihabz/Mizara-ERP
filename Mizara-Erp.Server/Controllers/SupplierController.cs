using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Repository;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using System.Data;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class SupplierController : ControllerBase
    {
        private readonly ILogger<SupplierController> logger;
        private readonly IUser iuser;
        private readonly ISupplier isupplier;

        public SupplierController(ILogger<SupplierController> _logger,IUser _iuser,ISupplier _isupplier)
        {
            logger = _logger;
            iuser = _iuser;
            isupplier = _isupplier;

        }
        [HttpPost("getSuppliers")]
        //[Authorize]
        public List<Supplier> getSuppliers()
        {
            List<Supplier> suppliers =new List<Supplier>();
            suppliers = isupplier.getSuppliers();
            return suppliers;
        }
        [HttpPost("deleteSupplier")]
       // [Authorize]
        public DbResult deleteSupplier([FromBody] int id)
        {
            DbResult dbResult=new DbResult();
            dbResult = isupplier.deleteSupplier(id);
            return dbResult;
        }

        [HttpPost("getSupplier")]
       // [Authorize]
        public Supplier getSupplier([FromBody] int id)
        {
            Supplier supplier = new Supplier();
            supplier = isupplier.getSupplier(id);
            return supplier;
        }
        [HttpPost("createOrUpdateSupplier")]
      //  [Authorize]
        public DbResult createOrUpdateSupplier([FromBody] Supplier supplier)
        {
            DbResult dbResult = new DbResult();
            dbResult = isupplier.createOrUpdateSupplier(supplier);
            return dbResult;
        }

        [HttpPost("getSupplierList")]
        [Authorize]
        public ActionResult getSupplierList()
        {
            DataTableConvert dataTableConvert = new DataTableConvert();
            DataTable datatable = isupplier.getSupplierList();
            var list = dataTableConvert.ConvertDataTableToList(datatable);

            return Ok(list);
        }

      
    }
}
