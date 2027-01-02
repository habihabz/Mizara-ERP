using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;
using System.Text.Json;

namespace Mizara_Erp.Server.Repository
{
    public class PurchaseAdvanceRepository : IPurchaseAdvance
    {
        private static readonly string[] AllowedExtensions = { ".pdf", ".jpg", ".jpeg", ".png", ".webp" };
        private const long MaxFileBytes = 10 * 1024 * 1024;

        private DBContext db;
        private readonly IConfiguration config;
        private readonly IWebHostEnvironment env;

        public PurchaseAdvanceRepository(DBContext _db, IConfiguration _config, IWebHostEnvironment _env)
        {
            db = _db;
            config = _config;
            env = _env;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public List<PurchaseAdvance> getPurchaseAdvances(PurchaseAdvanceFilter filter)
        {
            var parms = new[]
            {
                param("shop", SqlDbType.Int, filter.shop),
                param("status", SqlDbType.VarChar, filter.status ?? ""),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date),
            };
            return db.Set<PurchaseAdvance>().FromSqlRaw(
                "EXEC dbo.getPurchaseAdvances @shop, @status, @from_date, @to_date", parms).ToList();
        }

        public PurchaseAdvance getPurchaseAdvance(int id)
        {
            return db.Set<PurchaseAdvance>().FromSqlRaw("EXEC dbo.getPurchaseAdvance @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new PurchaseAdvance();
        }

        public List<PurchaseAdvanceBill> getPurchaseAdvanceBills(int id)
        {
            return db.Set<PurchaseAdvanceBill>().FromSqlRaw("EXEC dbo.getPurchaseAdvanceBills @id",
                param("id", SqlDbType.Int, id)).ToList();
        }

        public List<Expense> getPurchaseAdvanceExpenses(int id)
        {
            return db.Set<Expense>().FromSqlRaw("EXEC dbo.getPurchaseAdvanceExpenses @id",
                param("id", SqlDbType.Int, id)).ToList();
        }

        public DbResult createOrUpdatePurchaseAdvance(PurchaseAdvance p)
        {
            var bills = JsonSerializer.Serialize((p.bills ?? new()).Select(b => new
            {
                b.pab_id,
                pab_date = b.pab_date?.ToString("yyyy-MM-dd"),
                b.pab_supplier_name,
                b.pab_bill_no,
                b.pab_bill_amount,
                b.pab_paid_amount,
                b.pab_details,
                pab_file_path = string.IsNullOrEmpty(b.pab_file_path) ? null : Path.GetFileName(b.pab_file_path),
                b.pab_file_name,
            }));
            var expenses = JsonSerializer.Serialize((p.expenses ?? new()).Select(e => new
            {
                e.ex_id,
                ex_date = e.ex_date?.ToString("yyyy-MM-dd"),
                e.ex_category,
                e.ex_description,
                e.ex_paid_to,
                e.ex_amount,
                e.ex_reference,
            }));

            var parms = new[]
            {
                param("pa_id", SqlDbType.Int, p.pa_id),
                param("pa_date", SqlDbType.Date, p.pa_date),
                param("pa_shop", SqlDbType.Int, p.pa_shop),
                param("pa_person", SqlDbType.NVarChar, p.pa_person),
                param("pa_purpose", SqlDbType.NVarChar, p.pa_purpose),
                param("pa_supplier", SqlDbType.Int, p.pa_supplier),
                param("pa_cash_taken", SqlDbType.Decimal, p.pa_cash_taken),
                param("pa_bank_taken", SqlDbType.Decimal, p.pa_bank_taken),
                param("pa_bank_account", SqlDbType.Int, p.pa_bank_account),
                param("pa_bank_reference", SqlDbType.NVarChar, p.pa_bank_reference),
                param("settle", SqlDbType.Char, p.settle ?? "N"),
                param("pa_settle_date", SqlDbType.Date, p.pa_settle_date),
                param("pa_cash_returned", SqlDbType.Decimal, p.pa_cash_returned),
                param("pa_bank_returned", SqlDbType.Decimal, p.pa_bank_returned),
                param("pa_return_account", SqlDbType.Int, p.pa_return_account),
                param("pa_remarks", SqlDbType.NVarChar, p.pa_remarks),
                param("bills", SqlDbType.NVarChar, bills),
                param("expenses", SqlDbType.NVarChar, expenses),
                param("user", SqlDbType.Int, p.pa_upd_by),
            };
            foreach (var d in parms.Where(x => x.SqlDbType == SqlDbType.Decimal)) { d.Precision = 14; d.Scale = 2; }
            var result = db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdatePurchaseAdvance @pa_id,@pa_date,@pa_shop,@pa_person,@pa_purpose,@pa_supplier,@pa_cash_taken,@pa_bank_taken,@pa_bank_account,@pa_bank_reference,@settle,@pa_settle_date,@pa_cash_returned,@pa_bank_returned,@pa_return_account,@pa_remarks,@bills,@expenses,@user",
                parms).ToList().FirstOrDefault() ?? new DbResult();

            // Money book: the pot the cash came from / went back to (0 = cash box / same pot). Older apps send nothing.
            // pa_extra_pots: extra cash from other pots (JSON [{p, a}], part of the cash taken); null = keep as it is.
            if (result.id > 0 && (p.pa_pot != null || p.pa_return_pot != null || p.pa_extra_pots != null))
            {
                var pots = db.Set<DbResult>().FromSqlRaw("EXEC dbo.setPurchaseAdvancePots @pa_id, @pot, @return_pot, @extra",
                    param("pa_id", SqlDbType.Int, result.id),
                    param("pot", SqlDbType.Int, p.pa_pot ?? 0),
                    param("return_pot", SqlDbType.Int, p.pa_return_pot ?? 0),
                    param("extra", SqlDbType.NVarChar, p.pa_extra_pots)).ToList().FirstOrDefault();
                if (pots != null && pots.id <= 0) result.message += " — " + pots.message;
            }

            // Notes counted when taken / put back (null = keep; notes that no longer add up to the amount are cleared).
            if (result.id > 0)
            {
                var notes = db.Set<DbResult>().FromSqlRaw("EXEC dbo.setPurchaseAdvanceDenoms @pa_id, @take, @ret",
                    param("pa_id", SqlDbType.Int, result.id),
                    param("take", SqlDbType.NVarChar, p.pa_take_denoms),
                    param("ret", SqlDbType.NVarChar, p.pa_return_denoms)).ToList().FirstOrDefault();
                if (notes != null && notes.id <= 0) result.message += " — " + notes.message;
            }
            return result;
        }

        public DbResult deletePurchaseAdvance(int id)
        {
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.deletePurchaseAdvance @id",
                param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new DbResult();
        }

        public List<Dictionary<string, object?>> getSupplierAdvancePayments(PurchaseAdvanceFilter filter) =>
            readRows("dbo.getSupplierAdvancePayments", filter, withShop: false);

        public List<Dictionary<string, object?>> getSupplierPayments(PurchaseAdvanceFilter filter) =>
            readRows("dbo.getSupplierPayments", filter, withShop: true);

        public DbResult createOrUpdateSupplierPayment(SupplierPaymentEntry p)
        {
            var parms = new[]
            {
                param("spm_id", SqlDbType.Int, p.spm_id),
                param("spm_date", SqlDbType.Date, p.spm_date),
                param("spm_shop", SqlDbType.Int, p.spm_shop),
                param("spm_supplier_id", SqlDbType.BigInt, p.spm_supplier_id),
                param("spm_supplier_name", SqlDbType.NVarChar, p.spm_supplier_name),
                param("spm_amount", SqlDbType.Decimal, p.spm_amount),
                param("spm_payment_mode", SqlDbType.VarChar, p.spm_payment_mode),
                param("spm_account", SqlDbType.Int, p.spm_account),
                param("spm_reference", SqlDbType.NVarChar, p.spm_reference),
                param("spm_remarks", SqlDbType.NVarChar, p.spm_remarks),
                param("user", SqlDbType.Int, p.user),
            };
            return db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateSupplierPayment @spm_id, @spm_date, @spm_shop, @spm_supplier_id, @spm_supplier_name, @spm_amount, " +
                "@spm_payment_mode, @spm_account, @spm_reference, @spm_remarks, @user", parms).ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteSupplierPayment(int id) =>
            db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteSupplierPayment @id", param("id", SqlDbType.Int, id)).ToList().FirstOrDefault() ?? new DbResult();

        public DbResult markSupplierPaymentPosted(SupplierPaymentPostRequest r)
        {
            var parms = new[]
            {
                param("id", SqlDbType.Int, r.id),
                param("posted", SqlDbType.Char, r.posted == "N" ? "N" : "Y"),
                param("voucher_no", SqlDbType.NVarChar, r.voucher_no),
                param("user", SqlDbType.Int, r.user),
            };
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.markSupplierPaymentPosted @id, @posted, @voucher_no, @user", parms)
                .ToList().FirstOrDefault() ?? new DbResult();
        }

        /// <summary>Runs a period list procedure (@from_date / @to_date, optional @shop) and returns its rows as dictionaries.</summary>
        private List<Dictionary<string, object?>> readRows(string proc, PurchaseAdvanceFilter filter, bool withShop)
        {
            var to = (filter.to_date ?? IndiaTime.Today).Date;
            var from = (filter.from_date ?? to.AddMonths(-3)).Date;
            if (from > to) (from, to) = (to, from);
            var rows = new List<Dictionary<string, object?>>();
            using var cn = new SqlConnection(db.Database.GetConnectionString());
            using var cmd = new SqlCommand(proc, cn) { CommandType = CommandType.StoredProcedure, CommandTimeout = 30 };
            if (withShop) cmd.Parameters.Add(param("@shop", SqlDbType.Int, filter.shop));
            cmd.Parameters.Add(param("@from_date", SqlDbType.Date, from));
            cmd.Parameters.Add(param("@to_date", SqlDbType.Date, to));
            cn.Open();
            using var rd = cmd.ExecuteReader();
            while (rd.Read())
            {
                var row = new Dictionary<string, object?>();
                for (int i = 0; i < rd.FieldCount; i++) row[rd.GetName(i)] = rd.IsDBNull(i) ? null : rd.GetValue(i);
                rows.Add(row);
            }
            return rows;
        }

        public List<PurchaseJournalLine> getPurchaseAdvanceJournal(int id)
        {
            return db.Set<PurchaseJournalLine>().FromSqlRaw("EXEC dbo.getPurchaseAdvanceJournal @id",
                param("id", SqlDbType.Int, id)).ToList();
        }

        public DbResult markPurchaseAdvancePosted(PurchasePostRequest r)
        {
            var parms = new[]
            {
                param("id", SqlDbType.Int, r.id),
                param("posted", SqlDbType.Char, r.posted ?? "Y"),
                param("voucher_no", SqlDbType.NVarChar, r.voucher_no),
                param("posted_date", SqlDbType.Date, r.posted_date),
                param("user", SqlDbType.Int, r.user),
            };
            return db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.markPurchaseAdvancePosted @id, @posted, @voucher_no, @posted_date, @user", parms)
                .ToList().FirstOrDefault() ?? new DbResult();
        }

        // ─── Bill copies ─────────────────────────────────────
        // Folder: ConnectionStrings:FileLocation + "purchase-bills" when that drive exists,
        // otherwise <content root>/App_Data/Attachments/purchase-bills. Never under wwwroot.
        private string billFolder()
        {
            var configured = config["ConnectionStrings:FileLocation"];
            string root;
            var drive = string.IsNullOrWhiteSpace(configured) ? null : Path.GetPathRoot(Path.GetFullPath(configured));
            if (drive != null && Directory.Exists(drive))
                root = configured!;
            else
                root = Path.Combine(env.ContentRootPath, "App_Data", "Attachments");
            var folder = Path.Combine(root, "purchase-bills");
            Directory.CreateDirectory(folder);
            return folder;
        }

        public async Task<BillFileResult> saveBillFile(IFormFile file)
        {
            if (file == null || file.Length == 0)
                return new BillFileResult { message = "Please choose a file" };
            if (file.Length > MaxFileBytes)
                return new BillFileResult { message = "File is too large (max 10 MB)" };
            var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (!AllowedExtensions.Contains(ext))
                return new BillFileResult { message = "Only PDF or image files (JPG, PNG, WEBP) are allowed" };

            var stored = $"{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}{ext}";
            var full = Path.Combine(billFolder(), stored);
            await using (var fs = new FileStream(full, FileMode.CreateNew))
            {
                await file.CopyToAsync(fs);
            }
            return new BillFileResult { file_path = stored, file_name = Path.GetFileName(file.FileName), message = "Success" };
        }

        public string? getBillFilePath(string storedName)
        {
            if (string.IsNullOrWhiteSpace(storedName)) return null;
            var name = Path.GetFileName(storedName);            // no folders / traversal
            if (!AllowedExtensions.Contains(Path.GetExtension(name).ToLowerInvariant())) return null;
            var full = Path.Combine(billFolder(), name);
            return File.Exists(full) ? full : null;
        }
    }
}
