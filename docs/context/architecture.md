# Architecture & Backend (`Mizara-Erp.Server`)

ERP for **Mizara** (jewellery, cosmetics, perfume store). Created 2026-12-07 from the T-Comp laptop ERP (`c:\Users\HabeebRahman\source\repos\ERP`) as a template — laptop/Noon modules removed; architecture, style, UI, grids, charts and AI assistant kept.

```
Mizara-ERP/
├── Mizara-Erp.Server/        # ASP.NET Core 10 Web API (net10.0; SDK pinned in global.json) — also hosts the SPA in prod
├── mizara-erp.client/        # Angular 18 SPA (NgModule, NOT standalone)      → frontend.md
├── mizara-erp.desktop/       # Electron Windows app: window around the live Angular app → desktop.md
├── mizara-website/          # Public shop website (static) at mizarafancy.com → website.md
├── mizara-erp.mobile.app/    # Flutter 3.x / Dart 3.11                         → mobile.md
├── db/                       # SQL feature scripts                             → database-rules.md
├── docs/context/             # These AI/dev docs (start at README.md)
├── docs/reference-patterns/  # Non-compiled model pages from the original ERP  → recipes.md
├── tools/AzureSqlBackupTool/ # Export Azure SQL DB to .bacpac with retention
└── AGENTS.md                 # Mandatory rules for AI sessions
```

## Environments
| Item | Value |
| :--- | :--- |
| API (dev) | `https://localhost:7299` / `http://localhost:5133` (`Properties/launchSettings.json`) |
| SPA (dev) | `https://localhost:4200` (SpaProxy) |
| API (prod) | Ubuntu VPS: Nginx + Let's Encrypt → Kestrel `127.0.0.1:5000` (systemd `mizara-erp`) + local SQL Server 2022. Kit and steps are in `deploy/` (`README.md`, `setup-vps.sh`, `restore-db.sh`, `publish.ps1`). Prod settings are env vars in `/etc/mizara/mizara.env` (`Jwt__Key`, `ConnectionStrings__ConnectionStr`, ...). Set `environment.prod.ts` `serverHostAddress` and mobile `ApiConstants.defaultProductionUrl` to the domain. Note: `dotnet publish` alone does not include the SPA, so always use `publish.ps1` |
| DB (dev) | `Server=localhost;Database=Mizara-ERP` (Windows auth) — `ConnectionStrings:DevelopmentConnectionStr` |
| Swagger | `/swagger` |
| Currency / VAT / TZ | AED · `environment.vatRate = 5` · India time (IST, UTC+5:30): SQL `dbo.GetGulfTime()` (legacy name) = `dbo.GetIndiaTime()` (`db/set_india_time.sql`); C# `Services/IndiaTime.cs` (`IndiaTime.Now`, model `*_cre_date` defaults); Angular / Flutter use the device clock |

## Configuration (`appsettings.json`)
| Key | Purpose |
| :--- | :--- |
| `Jwt:Key` | JWT signing key (Program.cs, JwtAuthManager, JwtMiddleware) — never hard-code |
| `ConnectionStrings:ConnectionStr` / `DevelopmentConnectionStr` / `FileLocation` | Prod / dev DB, uploaded files root |
| `MobileApp:ApiKey` | Required `X-Mobile-Key` header value; must equal Flutter `ApiConstants.mobileApiKey` |
| `AllowedWebOrigins` | CORS + origin gate (any `localhost` port always allowed) |
| `OpenAi:ApiKey` | AI assistant (`AIRepository`) |
| `Smtp:*` | Forgot-password/username mail — keep in **user secrets** |
| `ConnectionStrings:QbizoConnectionStr` | Offline ERP (Qbizo) shop SQL Server over WireGuard (read-only login, `MIZARA`). Empty = server Qbizo off. Prod: env `ConnectionStrings__QbizoConnectionStr` |

## Backend layout
- `Program.cs` — DI, JWT, CORS (`CorsPolicy`), origin/mobile-key gate, Swagger, `MapFallbackToFile("/Index.html")`.
- `Controllers/` · `Services/I<Name>.cs` · `Repository/<Name>Repository.cs` · `Models/` (POCOs + `DBContext.cs`) · `Middleware/JwtMiddleware.cs`.
- Namespace `Mizara_Erp.Server` (underscore).

### Security pipeline
1. **Origin / mobile-key gate** (Program.cs): every `/api/*` request must come from an allowed origin **or** carry `X-Mobile-Key`; else 403. OPTIONS, Swagger, static files bypass.
2. **JWT Bearer** (`IJwtAuthManager`, 8 h); every action `[Authorize]` except login/forgot flows. **Remember me** (staff apps): `getlogin {remember: true, device}` also returns `refreshToken` (32 random bytes; only its SHA-256 is stored in `UserRefreshTokens`). `POST api/Login/refreshToken {refreshToken}` → new JWT + **new** refresh token (rotation, rate limit "auth"); replaying a used token revokes the whole session; sessions end after `REFRESH_TOKEN_DAYS` (30) unused / `REFRESH_TOKEN_MAX_DAYS` (90) total, on deactivation or any password change. `POST api/Login/logout {refreshToken}` ends it. Script `db/create_refresh_tokens.sql`.

### Layering (mandatory)
`Controller → Services/I<Name>.cs → Repository/<Name>Repository.cs → Stored Procedure`
- DI: `builder.Services.AddTransient<IX, XRepository>();` in Program.cs.
- `[Route("api/[controller]")]`; **every action `[HttpPost("camelCaseName")]`** (reads too), input `[FromBody]` (primitive, model, or `ReportParms` / `RequestParams`).
- Methods camelCase verb-first (`getConstants`, `createOrUpdateConstant`, `deleteConstant`).
- Fields: `private readonly ILogger<XController> logger; private readonly IX ix;`

### Data access
**A. CRUD via EF `FromSqlRaw`** (typed):
```csharp
var cn_id = new SqlParameter("cn_id", constant.cn_id);
var cn_val = new SqlParameter("cn_value", (object?)constant.cn_value ?? DBNull.Value);
return db.Set<DbResult>().FromSqlRaw("EXEC dbo.createOrUpdateConstant @cn_id, @cn_value, ...;", cn_id, cn_val, ...)
         .ToList().FirstOrDefault() ?? new DbResult();
```
- Types used with `db.Set<T>()` need a `DbSet` in `DBContext.cs` and `[Key]` (or `HasNoKey()`).
- Writes return `DbResult { int id; string message; }` — `id > 0` success.
- Positional `EXEC` order must equal SP parameter order; use a **typed** `SqlParameter` helper so empty dates/decimals reach SQL as `NULL` (see `EmployeeRepository`).

**B. Reports via ADO.NET → `DataTable`** (dynamic columns; template in `ReportRepository.cs`):
```csharp
var dt = new DataTable();
using (var cn = db.Database.GetDbConnection()) {
    cn.Open();
    using var cmd = cn.CreateCommand();
    cmd.CommandText = "getSalesReport"; cmd.CommandType = CommandType.StoredProcedure;
    cmd.Parameters.Add(new SqlParameter("@rp_date_range", p.rp_date_range ?? ""));
    using var r = cmd.ExecuteReader(); dt.Load(r);
}
return dt;
```
Controller returns `Ok(new DataTableConvert().ConvertDataTableToList(dt))`.

### Controller template
```csharp
[HttpPost("getConstants")]
[Authorize]
public ActionResult<List<AppConstant>> getConstants()
{
    try { return Ok(iconstant.getConstants()); }
    catch (Exception ex) {
        logger.LogError(ex, "Error in getConstants");
        return BadRequest(new { message = ex.Message });                 // reads
        // return BadRequest(new DbResult { id = 0, message = ex.Message }); // writes
    }
}
```

### Models
- Properties snake_case with table prefix matching DB columns (`cn_id`, `c_phone`), `[Display(Name = "...")]`; lookup ids `int?`, dates `DateTime?`, `*_name` display fields.
- Audit: `<p>_cre_by`, `<p>_cre_date`, `<p>_upd_by`, `<p>_upd_date` (+ `_cre_by_name`, `_upd_by_name`).
- **`ReportParms`**: `rp_date_range, rp_report_type, rp_flag, rp_user, rp_shop, rp_category, rp_make, rp_supplier, rp_customer, rp_sku, rp_invoice_no, rp_year, rp_month, rp_active_only`. Add a field only if none fits; mirror in `models/report.parms.model.ts`.
- **`RequestParams`** (C#) / `RequestParms` (TS): `id, sku, name, type, details, user, orderno, shop, category, dateRange, flag, make, status, remarks, ref_id`.

## Common commands
```bash
dotnet build Mizara-Erp.Server/Mizara-Erp.Server.csproj
dotnet run   --project Mizara-Erp.Server/Mizara-Erp.Server.csproj   # also starts the SPA proxy
cd mizara-erp.client && npm start          # https://localhost:4200
cd mizara-erp.client && npx ng build       # type-check / prod build
cd mizara-erp.mobile.app && flutter analyze && flutter test
sqlcmd -S localhost -E -d "Mizara-ERP" -i db/<script>.sql
```
