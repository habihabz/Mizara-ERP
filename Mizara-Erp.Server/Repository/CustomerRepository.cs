using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class CustomerRepository : ICustomer
    {
        private DBContext db;
        public CustomerRepository(DBContext _db)
        {
            db = _db;
        }

        public DbResult createOrUpdateCustomer(Customer customer)
        {
            var c_id = new SqlParameter("c_id", customer.c_id + "");
            var c_name = new SqlParameter("c_name", customer.c_name + "");
            var c_type = new SqlParameter("c_type", customer.c_type + "");
            var c_country_code = new SqlParameter("c_country_code", customer.c_country_code + "");
            var c_phone = new SqlParameter("c_phone", customer.c_phone + "");
            var c_w_country_code = new SqlParameter("c_w_country_code", customer.c_w_country_code + "");
            var c_whatsapp = new SqlParameter("c_whatsapp", customer.c_whatsapp + "");
            var c_email = new SqlParameter("c_email", customer.c_email + "");
            var c_active_yn = new SqlParameter("c_active_yn", customer.c_active_yn + "");
            var c_cre_by = new SqlParameter("c_cre_by", customer.c_cre_by + "");

            var dbresult = db.Set<DbResult>().FromSqlRaw(
                @"EXEC dbo.createOrUpdateCustomer  @c_id,@c_name,@c_type,@c_country_code,@c_phone,@c_w_country_code,@c_whatsapp,@c_email,@c_active_yn,@c_cre_by",
                c_id, c_name, c_type, c_country_code, c_phone, c_w_country_code, c_whatsapp, c_email, c_active_yn, c_cre_by
            ).ToList().FirstOrDefault() ?? new DbResult();

            return dbresult;
        }


        public DbResult deleteCustomer(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteCustomer @id;", _id).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public Customer getCustomer(int id)
        {
            var _id = new SqlParameter("id", id + "");
            var customer = db.Set<Customer>().FromSqlRaw("EXEC dbo.getCustomer @id;", _id).ToList().FirstOrDefault() ?? new Customer();
            return customer;
        }

        public DataTable getCustomerList()
        {
            var dataTable = new DataTable();
            using (var connection = db.Database.GetDbConnection())
            {
                connection.Open();

                using var command = connection.CreateCommand();
                command.CommandText = "getCustomers";
                command.CommandType = CommandType.StoredProcedure;

                using var reader = command.ExecuteReader();
                dataTable.Load(reader);
            }

            return dataTable;
        }

        public List<Customer> getCustomers()
        {
            var customers = db.Set<Customer>().FromSqlRaw("EXEC dbo.getCustomers;").ToList();
            return customers;
        }
    }
}
