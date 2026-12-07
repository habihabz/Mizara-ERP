using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Mizara_Erp.Server.Repository
{
    public class TableDetailRepository : ITableDetail
    {
        private DBContext db;

        public TableDetailRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult createOrUpdateTableDetail(TableDetail tableDetail)
        {
            var td_id = new SqlParameter("td_id", tableDetail.td_id + "");
            var td_table_name = new SqlParameter("td_table_name", tableDetail.td_table_name + "");
            var td_column_name = new SqlParameter("td_column_name", tableDetail.td_column_name + "");
            var td_remarks = new SqlParameter("td_remarks", tableDetail.td_remarks + "");
     

            var dbresult = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateTableDetail @td_id, @td_table_name, @td_column_name, @td_remarks;",
                td_id, td_table_name, td_column_name, td_remarks
            )
            .ToList()
            .FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public DbResult deleteTableDetail(int id)
        {
            var _id = new SqlParameter("id", id + "");

            var dbresult = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.deleteTableDetail @id;",
                _id
            )
            .ToList()
            .FirstOrDefault() ?? new DbResult();

            return dbresult;
        }

        public TableDetail getTableDetail(int id)
        {
            var _id = new SqlParameter("id", id + "");

            var detail = db.Set<TableDetail>().FromSqlRaw(
                "EXEC dbo.getTableDetail @id;",
                _id
            )
            .ToList()
            .FirstOrDefault() ?? new TableDetail();

            return detail;
        }

        public List<TableDetail> getTableDetails(int id )
        {
            var _id = new SqlParameter("id", id + "");
            return db.Set<TableDetail>().FromSqlRaw("EXEC dbo.getTableDetails @id;",_id).ToList();
        }


        public List<TableRemark> getTableRemarks()
        {
            return db.Set<TableRemark>().FromSqlRaw("EXEC dbo.getTableRemarks;").ToList();
        }

        public DbResult updateTableRemark(TableRemark tableRemark)
        {
            var _tr_id = new SqlParameter("tr_id", tableRemark.tr_id + "");
            var _tr_remarks = new SqlParameter("tr_remarks", tableRemark.tr_remarks + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.updateTableRemark @tr_id,@tr_remarks;", _tr_id, _tr_remarks)
            .ToList().FirstOrDefault() ?? new DbResult();
            

            return dbresult;
        }

        public TableRemark getTableRemark(int id)
        {
            var _id = new SqlParameter("id", id + "");

            var tableRemark = db.Set<TableRemark>().FromSqlRaw(
                "EXEC dbo.getTableRemark @id;",
                _id
            )
            .ToList()
            .FirstOrDefault() ?? new TableRemark();

            return tableRemark;
        }

        public DbResult updateColumnRemarks(TableDetail tableDetail)
        {
            var _td_id = new SqlParameter("td_id", tableDetail.td_id + "");
            var _td_remarks = new SqlParameter("td_remarks", tableDetail.td_remarks + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.updateColumnRemarks @td_id,@td_remarks;", _td_id, _td_remarks)
            .ToList().FirstOrDefault() ?? new DbResult();

            return dbresult;
        }
    }
}
