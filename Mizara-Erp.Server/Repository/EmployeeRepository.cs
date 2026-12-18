using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class EmployeeRepository : IEmployee
    {
        private DBContext db;
        public EmployeeRepository(DBContext _db)
        {
            db = _db;
        }

        // Typed parameters: dates/decimals must reach SQL as NULL (not "") when empty.
        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public DbResult createOrUpdateEmployee(Employee employee)
        {
            var parms = new[]
            {
                param("e_id", SqlDbType.Int, employee.e_id),
                param("e_code", SqlDbType.NVarChar, employee.e_code ?? ""),
                param("e_name", SqlDbType.NVarChar, employee.e_name ?? ""),
                param("e_designation", SqlDbType.Int, employee.e_designation ?? 0),
                param("e_shop", SqlDbType.Int, employee.e_shop ?? 0),
                param("e_country_code", SqlDbType.NVarChar, employee.e_country_code ?? ""),
                param("e_phone", SqlDbType.NVarChar, employee.e_phone ?? ""),
                param("e_home_country_code", SqlDbType.NVarChar, employee.e_home_country_code ?? ""),
                param("e_home_phone", SqlDbType.NVarChar, employee.e_home_phone ?? ""),
                param("e_email", SqlDbType.NVarChar, employee.e_email ?? ""),
                param("e_nationality", SqlDbType.NVarChar, employee.e_nationality ?? ""),
                param("e_join_date", SqlDbType.Date, employee.e_join_date),
                param("e_pay_type", SqlDbType.VarChar, employee.e_pay_type ?? "Fixed"),
                param("e_salary", SqlDbType.Decimal, employee.e_salary),
                param("e_aadhaar_no", SqlDbType.VarChar, employee.e_aadhaar_no ?? ""),
                param("e_aadhaar_details", SqlDbType.NVarChar, employee.e_aadhaar_details ?? ""),
                param("e_passport_no", SqlDbType.NVarChar, employee.e_passport_no ?? ""),
                param("e_passport_expiry", SqlDbType.Date, employee.e_passport_expiry),
                param("e_visa_expiry", SqlDbType.Date, employee.e_visa_expiry),
                param("e_user", SqlDbType.Int, employee.e_user ?? 0),
                param("e_remarks", SqlDbType.NVarChar, employee.e_remarks ?? ""),
                param("e_active_yn", SqlDbType.Char, employee.e_active_yn ?? "Y"),
                param("e_cre_by", SqlDbType.Int, employee.e_cre_by ?? 0),
            };

            var dbresult = db.Set<DbResult>().FromSqlRaw(
                @"EXEC dbo.createOrUpdateEmployee @e_id,@e_code,@e_name,@e_designation,@e_shop,@e_country_code,@e_phone,@e_home_country_code,@e_home_phone,@e_email,
                  @e_nationality,@e_join_date,@e_pay_type,@e_salary,@e_aadhaar_no,@e_aadhaar_details,@e_passport_no,@e_passport_expiry,
                  @e_visa_expiry,@e_user,@e_remarks,@e_active_yn,@e_cre_by",
                parms
            ).ToList().FirstOrDefault() ?? new DbResult();

            // other shops the staff member may work at (null = leave as they are)
            if (dbresult.id > 0 && employee.e_other_shops != null)
            {
                db.Set<DbResult>().FromSqlRaw("EXEC dbo.saveEmployeeShops @employee, @shops, @user",
                    param("employee", SqlDbType.Int, dbresult.id),
                    param("shops", SqlDbType.NVarChar, employee.e_other_shops),
                    param("user", SqlDbType.Int, employee.e_cre_by ?? 0)).ToList();
            }

            return dbresult;
        }

        public DbResult deleteEmployee(int id)
        {
            var _id = new SqlParameter("id", id);
            var dbresult = db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteEmployee @id;", _id).ToList().FirstOrDefault() ?? new DbResult();
            return dbresult;
        }

        public Employee getEmployee(int id)
        {
            var _id = new SqlParameter("id", id);
            var employee = db.Set<Employee>().FromSqlRaw("EXEC dbo.getEmployee @id;", _id).ToList().FirstOrDefault() ?? new Employee();
            return employee;
        }

        public List<Employee> getEmployees()
        {
            var employees = db.Set<Employee>().FromSqlRaw("EXEC dbo.getEmployees;").ToList();
            return employees;
        }
    }
}
