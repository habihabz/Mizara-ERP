using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class ExpenseRepository : IExpense
    {
        private DBContext db;
        public ExpenseRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public List<Expense> getExpenses(ExpenseFilter filter)
        {
            var parms = new[]
            {
                param("shop", SqlDbType.Int, filter.shop),
                param("category", SqlDbType.Int, filter.category),
                param("payment_mode", SqlDbType.VarChar, filter.payment_mode ?? ""),
                param("account", SqlDbType.Int, filter.account),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date),
            };
            return db.Set<Expense>().FromSqlRaw(
                "EXEC dbo.getExpenses @shop, @category, @payment_mode, @account, @from_date, @to_date", parms).ToList();
        }

        public Expense getExpense(int id)
        {
            return db.Set<Expense>().FromSqlRaw("EXEC dbo.getExpense @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new Expense();
        }

        public DbResult createOrUpdateExpense(Expense e)
        {
            var parms = new[]
            {
                param("ex_id", SqlDbType.Int, e.ex_id),
                param("ex_date", SqlDbType.Date, e.ex_date),
                param("ex_shop", SqlDbType.Int, e.ex_shop),
                param("ex_category", SqlDbType.Int, e.ex_category),
                param("ex_description", SqlDbType.NVarChar, e.ex_description),
                param("ex_paid_to", SqlDbType.NVarChar, e.ex_paid_to),
                param("ex_amount", SqlDbType.Decimal, e.ex_amount),
                param("ex_payment_mode", SqlDbType.VarChar, e.ex_payment_mode),
                param("ex_account", SqlDbType.Int, e.ex_account),
                param("ex_reference", SqlDbType.NVarChar, e.ex_reference),
                param("ex_remarks", SqlDbType.NVarChar, e.ex_remarks),
                param("user", SqlDbType.Int, e.ex_upd_by),
            };
            var result = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateExpense @ex_id,@ex_date,@ex_shop,@ex_category,@ex_description,@ex_paid_to,@ex_amount,@ex_payment_mode,@ex_account,@ex_reference,@ex_remarks,@user",
                parms).ToList().FirstOrDefault() ?? new DbResult();

            // Money book: the pot a cash expense was paid from (0 = the cash box). Older apps send nothing.
            if (result.id > 0 && e.ex_pot != null)
                db.Set<DbResult>().FromSqlRaw("EXEC dbo.setExpensePot @ex_id, @pot",
                    param("ex_id", SqlDbType.Int, result.id),
                    param("pot", SqlDbType.Int, e.ex_pot)).ToList();
            return result;
        }

        public DbResult deleteExpense(int id)
        {
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteExpense @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new DbResult();
        }
    }
}
