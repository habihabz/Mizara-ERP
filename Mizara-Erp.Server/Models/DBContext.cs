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

        // Master data & partners
        public DbSet<Make> Make { get; set; }
        public DbSet<MasterData> MasterDatas { get; set; }
        public DbSet<MasterType> MasterTypes { get; set; }
        public DbSet<Supplier> Suppliers { get; set; }
        public DbSet<Customer> Cutomers { get; set; }
        public DbSet<Shop> Shops { get; set; }
        public DbSet<CountryCode> CountryCodes { get; set; }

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
