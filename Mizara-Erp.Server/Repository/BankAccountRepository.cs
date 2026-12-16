using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class BankAccountRepository : IBankAccount
    {
        private DBContext db;
        public BankAccountRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public List<BankAccount> getBankAccounts(int shop)
        {
            return db.Set<BankAccount>().FromSqlRaw("EXEC dbo.getBankAccounts @shop",
                param("shop", SqlDbType.Int, shop)).ToList();
        }

        public BankAccount getBankAccount(int id)
        {
            return db.Set<BankAccount>().FromSqlRaw("EXEC dbo.getBankAccount @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new BankAccount();
        }

        public DbResult createOrUpdateBankAccount(BankAccount b)
        {
            var parms = new[]
            {
                param("ba_id", SqlDbType.Int, b.ba_id),
                param("ba_name", SqlDbType.NVarChar, b.ba_name),
                param("ba_bank_name", SqlDbType.NVarChar, b.ba_bank_name),
                param("ba_account_no", SqlDbType.NVarChar, b.ba_account_no),
                param("ba_ifsc", SqlDbType.NVarChar, b.ba_ifsc),
                param("ba_branch", SqlDbType.NVarChar, b.ba_branch),
                param("ba_type", SqlDbType.VarChar, b.ba_type),
                param("ba_opening_balance", SqlDbType.Decimal, b.ba_opening_balance),
                param("ba_shop", SqlDbType.Int, b.ba_shop),
                param("ba_remarks", SqlDbType.NVarChar, b.ba_remarks),
                param("ba_active_yn", SqlDbType.Char, b.ba_active_yn),
                param("ba_cre_by", SqlDbType.Int, b.ba_cre_by),
            };
            return db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateBankAccount @ba_id,@ba_name,@ba_bank_name,@ba_account_no,@ba_ifsc,@ba_branch,@ba_type,@ba_opening_balance,@ba_shop,@ba_remarks,@ba_active_yn,@ba_cre_by",
                parms).ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteBankAccount(int id)
        {
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteBankAccount @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new DbResult();
        }

        public List<BankLedger> getBankLedger(BankLedgerFilter filter)
        {
            var parms = new[]
            {
                param("account", SqlDbType.Int, filter.account),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date),
            };
            return db.Set<BankLedger>().FromSqlRaw("EXEC dbo.getBankLedger @account, @from_date, @to_date", parms)
                .AsNoTracking().ToList();
        }
    }
}
