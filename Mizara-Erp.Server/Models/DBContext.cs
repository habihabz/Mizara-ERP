using Microsoft.EntityFrameworkCore;

namespace Mizara_Erp.Server.Models
{
    public class DBContext : DbContext
    {
        public DBContext(DbContextOptions<DBContext> options) : base(options) { }

        // Auth, roles & menus
        public DbSet<User> Users { get; set; }
        public DbSet<Menu> Menus { get; set; }
        public DbSet<Role> Roles { get; set; }
        public DbSet<MenuType> MenuTypes { get; set; }
        public DbSet<PasswordResetResult> PasswordResetResults { get; set; }
        public DbSet<UsernameReminder> UsernameReminders { get; set; }

        // Common write result of every createOrUpdate*/delete* SP
        public DbSet<DbResult> DbResult { get; set; }

        // "Remember me" refresh-token rotation (useRefreshToken)
        public DbSet<RefreshTokenResult> RefreshTokenResults { get; set; }

        // Offline ERP: WhatsApp community invites
        public DbSet<WhatsAppInvite> WhatsAppInvites { get; set; }

        // Master data & partners
        public DbSet<Make> Make { get; set; }
        public DbSet<MasterData> MasterDatas { get; set; }
        public DbSet<MasterType> MasterTypes { get; set; }
        public DbSet<Supplier> Suppliers { get; set; }
        public DbSet<Customer> Cutomers { get; set; }
        public DbSet<Shop> Shops { get; set; }
        public DbSet<ShopDocument> ShopDocuments { get; set; }
        public DbSet<CountryCode> CountryCodes { get; set; }

        // HR
        public DbSet<Employee> Employees { get; set; }
        public DbSet<Attendance> Attendance { get; set; }
        public DbSet<PayrollReport> PayrollReport { get; set; }
        public DbSet<SalaryAdvance> SalaryAdvances { get; set; }
        public DbSet<StaffPurchase> StaffPurchases { get; set; }
        public DbSet<SalaryAddition> SalaryAdditions { get; set; }
        public DbSet<SalarySheetRow> SalarySheet { get; set; }

        // Mobile menu allocation
        public DbSet<MobileRoleMenu> MobileRoleMenus { get; set; }
        public DbSet<MyMobileMenu> MyMobileMenus { get; set; }
        public DbSet<MobileMenuAccess> MobileMenuAccess { get; set; }

        // Shop website
        public DbSet<WebSetting> WebSettings { get; set; }
        public DbSet<WebSlide> WebSlides { get; set; }
        public DbSet<WebCollection> WebCollections { get; set; }
        public DbSet<WebProduct> WebProducts { get; set; }
        public DbSet<WebEnquiry> WebEnquiries { get; set; }

        // Accounts (cash & bank)
        public DbSet<BankAccount> BankAccounts { get; set; }
        public DbSet<DailyCash> DailyCash { get; set; }
        public DbSet<DailyCashBank> DailyCashBanks { get; set; }
        public DbSet<Expense> Expenses { get; set; }
        public DbSet<PurchaseAdvance> PurchaseAdvances { get; set; }
        public DbSet<PurchaseAdvanceBill> PurchaseAdvanceBills { get; set; }
        public DbSet<PurchaseJournalLine> PurchaseJournalLines { get; set; }
        public DbSet<BankLedger> BankLedger { get; set; }

        // Configuration & logging
        public DbSet<AppConstant> Constants { get; set; }
        public DbSet<ErrorLog> ErrorLogs { get; set; }

        // AI chatbot
        public DbSet<TableColumnInfo> TableColumnInfos { get; set; }
        public DbSet<TableDetail> TableDetails { get; set; }
        public DbSet<TableRemark> TableRemarks { get; set; }
        public DbSet<AiRule> AiRules { get; set; }
        public DbSet<ProcedureInfo> ProcedureInfo { get; set; }
        public DbSet<Chat> Chats { get; set; }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            base.OnModelCreating(modelBuilder);

            // Globally set decimal precision to avoid truncation warnings
            foreach (var property in modelBuilder.Model.GetEntityTypes()
                .SelectMany(t => t.GetProperties())
                .Where(p => p.ClrType == typeof(decimal) || p.ClrType == typeof(decimal?)))
            {
                property.SetColumnType("decimal(18,2)");
            }
        }
    }
}
