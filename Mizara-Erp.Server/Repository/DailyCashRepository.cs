using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Text.Json;

namespace Mizara_Erp.Server.Repository
{
    public class DailyCashRepository : IDailyCash
    {
        private DBContext db;
        public DailyCashRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public List<DailyCash> getDailyCashList(DailyCashFilter filter)
        {
            var parms = new[]
            {
                param("shop", SqlDbType.Int, filter.shop),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date),
            };
            return db.Set<DailyCash>().FromSqlRaw("EXEC dbo.getDailyCashList @shop, @from_date, @to_date", parms).ToList();
        }

        public DailyCash getDailyCash(DailyCashKey key)
        {
            var parms = new[]
            {
                param("id", SqlDbType.Int, key.id),
                param("shop", SqlDbType.Int, key.shop),
                param("date", SqlDbType.Date, key.date),
            };
            return db.Set<DailyCash>().FromSqlRaw("EXEC dbo.getDailyCash @id, @shop, @date", parms)
                .ToList().FirstOrDefault() ?? new DailyCash();
        }

        public List<DailyCashBank> getDailyCashBanks(DailyCashKey key)
        {
            var parms = new[]
            {
                param("id", SqlDbType.Int, key.id),
                param("shop", SqlDbType.Int, key.shop),
                param("date", SqlDbType.Date, key.date),
            };
            return db.Set<DailyCashBank>().FromSqlRaw("EXEC dbo.getDailyCashBanks @id, @shop, @date", parms).ToList();
        }

        public DbResult createOrUpdateDailyCash(DailyCash d, int user)
        {
            var banks = JsonSerializer.Serialize((d.dc_banks ?? new List<DailyCashBank>())
                .Select(b => new { a = b.dcb_account, o = b.dcb_opening_balance, c = b.dcb_closing_balance }));

            var parms = new[]
            {
                param("dc_id", SqlDbType.Int, d.dc_id),
                param("dc_shop", SqlDbType.Int, d.dc_shop),
                param("dc_date", SqlDbType.Date, d.dc_date),
                param("dc_opening_denoms", SqlDbType.NVarChar, d.dc_opening_denoms),
                param("dc_closing_denoms", SqlDbType.NVarChar, d.dc_closing_denoms),
                param("dc_erp_cash", SqlDbType.Decimal, d.dc_erp_cash),
                param("dc_erp_bank", SqlDbType.Decimal, d.dc_erp_bank),
                param("dc_collection_account", SqlDbType.Int, d.dc_collection_account),
                param("dc_bank_deposit", SqlDbType.Decimal, d.dc_bank_deposit),
                param("dc_deposit_account", SqlDbType.Int, d.dc_deposit_account),
                param("dc_savings", SqlDbType.Decimal, d.dc_savings),
                param("dc_savings_source", SqlDbType.VarChar, d.dc_savings_source),
                param("dc_savings_account", SqlDbType.Int, d.dc_savings_account),
                param("dc_remarks", SqlDbType.NVarChar, d.dc_remarks),
                param("banks", SqlDbType.NVarChar, banks),
                param("close_day", SqlDbType.Char, d.dc_close_day),
                param("user", SqlDbType.Int, user),
            };
            var result = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateDailyCash @dc_id,@dc_shop,@dc_date,@dc_opening_denoms,@dc_closing_denoms,@dc_erp_cash,@dc_erp_bank,@dc_collection_account,@dc_bank_deposit,@dc_deposit_account,@dc_savings,@dc_savings_source,@dc_savings_account,@dc_remarks,@banks,@close_day,@user",
                parms).ToList().FirstOrDefault() ?? new DbResult();

            // Money book: which notes went to the savings box / bank at close. Older clients send nothing.
            if (result.id > 0 && (d.dc_savings_denoms != null || d.dc_deposit_denoms != null))
            {
                var moves = db.Set<DbResult>().FromSqlRaw("EXEC dbo.setDailyCashMoves @dc_id, @savings, @deposit",
                    param("dc_id", SqlDbType.Int, result.id),
                    param("savings", SqlDbType.NVarChar, d.dc_savings_denoms),
                    param("deposit", SqlDbType.NVarChar, d.dc_deposit_denoms)).ToList().FirstOrDefault();
                if (moves != null && moves.id <= 0) result.message += " — " + moves.message;
            }
            return result;
        }

        public DbResult getShopCollectionAccount(int shop) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.getShopCollectionAccount @shop", param("shop", SqlDbType.Int, shop))
                .ToList().FirstOrDefault() ?? new DbResult();

        public DbResult setShopCollectionAccount(int shop, int account) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.setShopCollectionAccount @shop, @account",
                param("shop", SqlDbType.Int, shop), param("account", SqlDbType.Int, account)).ToList().FirstOrDefault() ?? new DbResult();

        public DbResult deleteDailyCash(int id)
        {
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteDailyCash @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new DbResult();
        }
    }
}
