using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Mvc;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class TableDetailController : ControllerBase
    {
        private readonly ILogger<TableDetailController> ilogger;
        private readonly IUser iuser;
        private readonly ITableDetail itableDetail;

        public TableDetailController(
            ILogger<TableDetailController> ilogger,
            IUser iuser,
            ITableDetail itableDetail)
        {
            this.ilogger = ilogger;
            this.iuser = iuser;
            this.itableDetail = itableDetail;
        }


        [HttpPost("getTableRemarks")]
        public List<TableRemark> getTableRemarks()
        {
            return itableDetail.getTableRemarks();
        }


        [HttpPost("getTableDetails")]
        public List<TableDetail> getTableDetails([FromBody] int id)
        {
            return itableDetail.getTableDetails(id);
        }

        [HttpPost("getTableDetail")]
        public TableDetail getTableDetail([FromBody] int id)
        {
            return itableDetail.getTableDetail(id);
        }

        [HttpPost("deleteTableDetail")]
        public DbResult deleteTableDetail([FromBody] int id)
        {
            return itableDetail.deleteTableDetail(id);
        }

        [HttpPost("createOrUpdateTableDetail")]
        public DbResult createOrUpdateTableDetail([FromBody] TableDetail detail)
        {
            return itableDetail.createOrUpdateTableDetail(detail);
        }

        [HttpPost("updateTableRemark")]
        public DbResult updateTableRemark([FromBody] TableRemark tableRemark)
        {
            return itableDetail.updateTableRemark(tableRemark);
        }


        [HttpPost("getTableRemark")]
        public TableRemark getTableRemark([FromBody] int id)
        {
            return itableDetail.getTableRemark(id);
        }


        [HttpPost("updateColumnRemarks")]
        public DbResult updateColumnRemarks([FromBody] TableDetail tableDetail)
        {
            return itableDetail.updateColumnRemarks(tableDetail);
        }

    }
}
