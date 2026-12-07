# Mizara ERP — Project Context, Standards & UI Design Guide

> **Purpose for AI Agents & Developers**
> Read this document first before inspecting source files. It consolidates the architecture, coding standards, UI design system, database conventions, and a file map for every sub-project, so you can go straight to the right files instead of scanning the repo.
>
> **Origin:** this solution was created on 2026-12-07 as a template from the T-Comp laptop ERP (`c:\Users\HabeebRahman\source\repos\ERP`). All laptop / Noon-marketplace modules were removed; the architecture, coding style, UI design system, grids, charts and AI assistant were kept.
> **Keep it current:** when you add a controller, page, SP script or convention, update the relevant section (especially §9 Domain Index) in the same change.

---

## 1. High-Level System Architecture

ERP for **Mizara**, a fancy store selling **jewellery, cosmetics and perfume**: master data, suppliers, customers, shops, users/roles/menus, configurable constants, error logging and an AI assistant that answers questions from the database and draws charts. Products, purchasing, sales/POS and stock are **not built yet** — see §11.

```
c:\Users\HabeebRahman\source\repos\Mizara-ERP\
├── Mizara-Erp.Server/        # Backend: ASP.NET Core 8 Web API (.NET 8, C# 12) — also hosts the SPA in production
├── mizara-erp.client/        # Frontend: Angular 18 SPA (NgModule-based, NOT standalone)
├── mizara-erp.mobile.app/    # Mobile: Flutter 3.x / Dart 3.11 (Android/iOS)
├── db/                       # SQL Server feature scripts (tables, stored procedures, menu registration)
├── docs/
│   ├── PROJECT_CONTEXT.md    # This file
│   └── reference-patterns/   # Source of model pages from the original ERP (NOT compiled) — see §10
├── tools/AzureSqlBackupTool/ # Console tool: export the Azure SQL DB to .bacpac with retention
└── AGENTS.md                 # Mandatory rules for AI sessions
```

### Ports & Environments

| Item | Value |
| :--- | :--- |
| Backend API (dev) | `https://localhost:7299` / `http://localhost:5133` (see `Mizara-Erp.Server/Properties/launchSettings.json`) |
| Frontend SPA (dev) | `https://localhost:4200` (SpaProxy) |
| API host (prod) | **Not deployed yet** — set `environment.prod.ts` `serverHostAddress` and `ApiConstants.defaultProductionUrl` (mobile) |
| Database (dev) | `Server=localhost;Database=mizara-erp` (Windows auth) — `ConnectionStrings:DevelopmentConnectionStr` |
| Swagger | `/swagger` |
| Currency | AED · VAT rate `5` (`environment.vatRate`) |
| Timezone | Gulf Standard Time (UTC+4) — SQL `dbo.GetGulfTime()` |

### Configuration & secrets (`Mizara-Erp.Server/appsettings.json`)
| Key | Purpose |
| :--- | :--- |
| `Jwt:Key` | JWT signing key — read by `Program.cs`, `JwtAuthManager`, `JwtMiddleware` (no hard-coded fallback). |
| `ConnectionStrings:ConnectionStr` / `DevelopmentConnectionStr` | Production / development database. |
| `MobileApp:ApiKey` | Value the mobile app must send in `X-Mobile-Key`; must equal `ApiConstants.mobileApiKey` in the Flutter app. |
| `AllowedWebOrigins` | Web origins allowed by CORS and the origin gate (any `localhost` port is always allowed). |
| `OpenAi:ApiKey` | Used by the AI assistant (`AIRepository`). |
| `Smtp:*` (`Host`, `Port`, `UserName`, `Password`, `FromName`, `FromEmail`) | Mail for forgot-password / forgot-username. Keep in **user secrets** (`UserSecretsId` in the csproj), not in the repo. |

---

## 2. Backend (`Mizara-Erp.Server`)

- **Entrypoint**: `Program.cs` — DI registration, JWT, CORS, origin/mobile-key gate, Swagger, `MapFallbackToFile("/Index.html")`.
- **Folders**: `Controllers/` · `Services/` (interfaces, `I<Name>.cs`) · `Repository/` (`<Name>Repository.cs`) · `Models/` (POCOs + `DBContext.cs`) · `Middleware/JwtMiddleware.cs`.
- **Root namespace**: `Mizara_Erp.Server` (the project name contains a hyphen, so the namespace uses an underscore).

### 2.1 Security pipeline
1. **Origin / Mobile-key gate** (custom middleware in `Program.cs`): every `/api/*` request must either come from an allowed web origin (`AllowedWebOrigins` + any `localhost`/`127.0.0.1` port) **or** carry `X-Mobile-Key: <MobileApp:ApiKey>`. Otherwise `403`. OPTIONS, Swagger and static files bypass.
2. **JWT Bearer** via `JwtAuthManager` (`IJwtAuthManager`). Every action is decorated with `[Authorize]` except login/forgot-password flows.
3. **CORS policy** name: `CorsPolicy`.

### 2.2 Layering standard (mandatory)

```
Controller  ──►  Service interface (Services/I<Name>.cs)  ──►  Repository (Repository/<Name>Repository.cs)  ──►  Stored Procedure
```

- **DI**: register every pair as **Transient** in `Program.cs`: `builder.Services.AddTransient<IAppConstant, AppConstantRepository>();`
- **Routes**: `[Route("api/[controller]")]`, and **all actions are `[HttpPost("camelCaseName")]`** — including reads. Parameters come `[FromBody]` (a primitive, a model, or a `*Parms` class such as `ReportParms`, `RequestParams`).
- **Naming**: methods are camelCase and verb-first (`getConstants`, `createOrUpdateConstant`, `deleteConstant`, `getSalesReport`).
- **Constructor fields**: `private readonly ILogger<XController> logger; private readonly IX ix;` injected via `_logger`, `_ix`.

### 2.3 Data-access patterns

**A. Entity/CRUD SP via EF `FromSqlRaw`** (typed result, e.g. `AppConstantRepository.cs`, `SupplierRepository.cs`):
```csharp
var cn_id  = new SqlParameter("cn_id", constant.cn_id);
var cn_val = new SqlParameter("cn_value", (object?)constant.cn_value ?? DBNull.Value);
return db.Set<DbResult>()
    .FromSqlRaw("EXEC dbo.createOrUpdateConstant @cn_id, @cn_value, ...;", cn_id, cn_val, ...)
    .ToList()
    .FirstOrDefault() ?? new DbResult();
```
- Any type used with `db.Set<T>()` must be registered in `DBContext.cs` and have a `[Key]` (or `HasNoKey()` in `OnModelCreating`).
- Write operations return **`DbResult { int id; string message; }`** — `id > 0` = success, `id = 0` = failure with `message`.

**B. Report SP via ADO.NET → `DataTable`** (dynamic columns). Template is commented in `Repository/ReportRepository.cs` and `Controllers/ReportController.cs`:
```csharp
var dataTable = new DataTable();
using (var connection = db.Database.GetDbConnection())
{
    connection.Open();
    using var command = connection.CreateCommand();
    command.CommandText = "getSalesReport";
    command.CommandType = CommandType.StoredProcedure;
    command.Parameters.Add(new SqlParameter("@rp_date_range", reportParms.rp_date_range ?? ""));
    using var reader = command.ExecuteReader();
    dataTable.Load(reader);
}
return dataTable;
```
The controller converts it with `new DataTableConvert().ConvertDataTableToList(datatable)` and returns `Ok(list)`.

### 2.4 Controller template
```csharp
[HttpPost("getConstants")]
[Authorize]
public ActionResult<List<AppConstant>> getConstants()
{
    try { return Ok(iconstant.getConstants()); }
    catch (Exception ex)
    {
        logger.LogError(ex, "Error in getConstants");
        return BadRequest(new { message = ex.Message });          // reads
        // return BadRequest(new DbResult { id = 0, message = ex.Message });  // writes
    }
}
```

### 2.5 Models
- Property names are **snake_case with a table prefix** matching the DB column (`cn_id`, `s_name`, `c_phone`), annotated with `[Display(Name = "...")]`.
- Audit columns on every table: `<p>_cre_by`, `<p>_cre_date`, `<p>_upd_by`, `<p>_upd_date` (+ `_cre_by_name` / `_upd_by_name` for display).
- Report filters reuse **`ReportParms`** (`rp_date_range`, `rp_report_type`, `rp_flag`, `rp_user`, `rp_shop`, `rp_category`, `rp_make` (brand), `rp_supplier`, `rp_customer`, `rp_sku`, `rp_invoice_no`, `rp_year`, `rp_month`, `rp_active_only`). Add a new `rp_*` field only if no existing one fits, and mirror it in `mizara-erp.client/src/app/models/report.parms.model.ts`.
- Generic list/lookup bodies use **`RequestParams`** (C#) / `RequestParms` (TS): `id, sku, name, type, details, user, orderno, shop, category, dateRange, flag, make, status, remarks, ref_id`.

---

## 3. Database (`db/` & SQL Server)

### 3.0 Database at a glance
- **Engine**: SQL Server (local for dev) / Azure SQL Database (prod), single schema **`dbo`**.
- **Database `Mizara-ERP`** was restored from the TCOMP ERP backup and cleaned with `db/cleanup_after_tcomp_restore.sql` (keeps only the 17 tables / SPs / functions below, drops all laptop & Noon objects, prunes `Menus`/`RoleMenu`, AI table metadata and laptop master-data types, deactivates laptop AI rules, drops the laptop columns). `db/create_table_detail_and_error_log_procs.sql` adds 4 SPs that the code called but the original DB never had. A pre-cleanup backup is `Mizara-ERP_before_cleanup_20261207.bak` in the local SQL Server backup folder. Still TODO: a schema-only `db/00_base_schema.sql` for creating a fresh database (prod).
- **Keep-lists**: when you add a table/SP/function, it survives a re-run of the cleanup script only if added to its keep-list — in practice, never re-run it after new modules exist.
- **Relationships are by convention, not by FKs.** Integer columns hold the id of the related row (`*_cre_by` → `Users.u_id`, `c_type` → `MasterData.md_id`). Always join lookups with **`LEFT JOIN`** (and the `md_type` filter) so missing lookups never drop rows.

#### Objects the kept modules call
| Module | Tables | Stored procedures / functions |
| :--- | :--- | :--- |
| Auth & users | `Users`, `roles`, `PasswordResetCodes` | `getlogin`, `getUsers`, `getUser`, `getUserByUsername`, `createOrUpdateUser`, `deleteUser`, `updateUserPassword`, `getRoles`, `getRole`, `createOrUpdateRole`, `deleteRole`, `sendPasswordResetCode`, `verifyPasswordResetCode`, `resetPassword`, `sendUsernameReminder` (`FORGOT_PASSWORD_RESET.sql`) |
| Menus & permissions | `Menus`, `RoleMenu` | `getMenus`, `getMenu`, `getMenuTypes`, `getMenusByType`, `getMenusByRoleAndType`, `getMenuItemByRoleAndParrent`, `createOrUpdateMenu`, `deleteMenu`, `createOrUpdateRoleMenu`, `checkOptionAllocatedByValue`; functions `fn_hasOption`, `fn_checkOptionAllocatedByValue` |
| Master data & brands | `MasterData`, `Make` | `getMasterDatas`, `getMasterData`, `getMasterDataTypes`, `getMasterDatasByType`, `createOrUpdateMasterData`, `deleteMasterData`, `getMakes`, `getMake`, `createOrUpdateMake`, `deleteMake` |
| Partners & locations | `Suppliers`, `Customers`, `Shops`, `CountryCodes` | `get*s`, `get*`, `createOrUpdate*`, `delete*` for `Supplier`, `Customer`, `Shop`, `CountryCode` |
| Config & logs | `Constants`, `ErrorLogs` | `getConstants`, `getConstant`, `getConstantByKey`, `createOrUpdateConstant`, `updateConstantValue`, `deleteConstant` (`create_constants.sql`); `getErrorLogs`, `getErrorLog`, `createOrUpdateErrorLog`, `deleteErrorLog` |
| AI assistant | `Chats`, `AiRules`, `TableDetails`, `TableRemarks` | `getChat`, `getChats`, `getChatsBySession`, `deleteChat`, `savePrompt`, `clearSavedPrompt`, `reportPrompt`, `getMySavedChats`, `getMyMostUsedPrompts`, `getAiRules`, `getAiRule`, `createOrUpdateAiRule`, `deleteAiRule`, `getTableDetails`, `getTableDetail`, `createOrUpdateTableDetail`, `deleteTableDetail`, `getTableRemarks`, `getTableRemark`, `updateTableRemark`, `updateColumnRemarks`, `getTableInformations`, `getProcedures`, `getProcedure` |
| Helpers | — | `GetGulfTime`, `SplitString` |

> Laptop columns dropped from the DB (and the API): `Suppliers.s_gen_serial_yn`, `Shops.s_box_allocation_yn`, `CountryCodes.cc_noon_code`, `CountryCodes.cc_noon_fbn_fee`. `createOrUpdateSupplier` / `createOrUpdateShop` were rewritten without them (positional `EXEC` in the repositories must match the SP parameter order). Also kept: `CalculateVat(@AmountType 'Inclusive'|'Exclusive'|'Import', @Price, @VatRate)` for the future POS.

### 3.0.1 Naming conventions
| Element | Convention | Examples |
| :--- | :--- | :--- |
| Tables | PascalCase, usually plural | `Users`, `Menus`, `Suppliers`, `Customers`, `Constants` (planned: `Products`, `SalesInvoices`, `StockLedger`) |
| Columns | `<prefix>_<snake_case>`; prefix = table abbreviation | `cn_value`, `c_phone`, `ma_name` |
| Primary key | `<prefix>_id INT IDENTITY` | `cn_id`, `c_id` |
| Audit | `<p>_cre_by INT`, `<p>_cre_date DATETIME` (+ `<p>_upd_by`, `<p>_upd_date`) | |
| Flags | `CHAR(1)` `'Y'`/`'N'` named `*_yn` | `c_active_yn` |
| Money | `DECIMAL(18,2)` | |
| Procedures | camelCase verb-first: `get*`, `createOrUpdate*`, `delete*`, `update*`, `upload*`, `recover*`, `validate*`, `toggle*` | `getConstants`, `createOrUpdateSupplier` |
| Functions | `fn_<camelCase>` (+ legacy `GetGulfTime`, `SplitString`) | `fn_hasOption` |
| Indexes | `IX_<Table>_<Cols>`, unique `UX_<Table>_<Col>` | |
| Defaults | `DF_<Table>_<Col>` | `DF_Constants_CreDate` |

> ⚠️ The prefix `s_` is shared by **`Shops`** and **`Suppliers`** — always alias tables and qualify columns when both are in a query. Pick unique prefixes for new tables.

### 3.0.2 Key helper functions
| Function | Purpose |
| :--- | :--- |
| `dbo.GetGulfTime()` | `GETDATE() AT TIME ZONE 'UTC' AT TIME ZONE 'Arabian Standard Time'` — the only "now". |
| `dbo.SplitString(@Input)` | Returns table `(Item)`; converts CR/LF to commas and skips empty items, but **not tabs** — normalize `CHAR(9)` first (see §3.2). `STRING_SPLIT` is also fine. |
| `dbo.fn_hasOption(@user, '<Key>')` | Returns `'Y'/'N'` — user's role has the option permission. |
| `dbo.fn_checkOptionAllocatedByValue(@user, '<Key>')` | Row-set version of the above (use with `EXISTS`). |

**Option (fine-grained) permissions** are rows in `Menus` with **`m_type = 'Option'`** and `m_link = '<OptionKey>'`, granted to roles via `RoleMenu`. Check them in SQL with `fn_hasOption`. Example keys to create for the shop: `RestrictCostInformation`, `DeleteRecentSale`, `DeleteOldSale`, `GiveDiscountAbove10Pct`.

### 3.0.3 Status, history & audit model
- **`MasterData.md_type`** holds every small lookup list. Suggested types for the store: `Category`, `SubCategory`, `Unit`, `PaymentMode`, `CustomerType`, `FragranceFamily`, `Metal`, `Karat`, `Gender`.
- **History tables** — write to them instead of losing information (e.g. a future `PriceHistory`, `StockMovementHistory`).
- **Soft-delete with recovery** (pattern from the original ERP, see `docs/reference-patterns/master-detail-transaction/*.sql`): before deleting a sale/return, snapshot the rows as JSON (`FOR JSON PATH, INCLUDE_NULL_VALUES`) into a `*DeleteHistory` table with a reason, so they can be recovered.
- **`Constants`** holds configurable values (cut-off dates, thresholds) read by key — never hard-code them.

### 3.1 Script conventions
- One script per feature, `snake_case.sql` (e.g. `create_constants.sql`), containing in order: tables (guarded by `IF OBJECT_ID ... IS NULL`), seed data, procedures, then **menu registration**.
- Use **`CREATE OR ALTER PROC dbo.<camelCaseName>`**, `SET NOCOUNT ON;`, batches separated by `GO`.
- SP parameters mirror the API parm names (`@rp_supplier INT = 0`, `@rp_date_range VARCHAR(50) = ''`) with safe defaults.
- **Date ranges** arrive as `'yyyy-MM-dd,yyyy-MM-dd'`; split on the comma with `TRY_CAST(... AS DATE)`; empty string = no date filter.
- **Report column aliases are human-readable** (`[Invoice No]`, `[Selling Price]`, `[Created On]`) — the Angular grid uses them directly as headers, totals and filters. Columns ending in ` On` are treated as date-times by the UI.
- Money: `CAST(ISNULL(x, 0) AS DECIMAL(18,2))`. Flags are `'Y'/'N'` chars, displayed as `'Yes'/'No'` or status words.
- User display name: `TRIM(CONCAT(ISNULL(u.u_username,''), ' ', ISNULL(u.u_name,'')))`.
- **Menu registration** (makes the page appear in the sidebar): insert into `dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)` guarded by `IF NOT EXISTS`, then grant to the admin role in `dbo.RoleMenu (rm_role = 1, rm_menu, ...)`. `m_type` is `'Menu'` (sidebar group, `m_parrent = 0`), `'MenuItem'` (page, `m_link` = Angular route path) or `'Option'` (permission key). Keep the legacy spelling `m_parrent`.
- **Write procedures** end with a single result row **`SELECT <id> AS id, '<text>' AS message`** (`id > 0` success, `0` failure) — the API maps it to `DbResult`. Validation failures: `SELECT 0 AS id, 'reason' AS message; RETURN;`.
- **Multi-step writes** (posting, delete-with-history, uploads): wrap in `BEGIN TRY / BEGIN TRAN … COMMIT / END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; SELECT 0 AS id, ERROR_MESSAGE() AS message; END CATCH`.
- Prefer `#temp` tables / table variables for staging and `TRY_CAST` for user-supplied values; `FOR JSON PATH` only for snapshots/JSON outputs.
- New tables: `<prefix>_id INT IDENTITY` PK named `PK_<Table>`, audit columns with `DEFAULT (dbo.GetGulfTime())`, `*_yn CHAR(1)` flags, and an `IX_` index on every column you filter/join by (SKU, barcode, dates).

### 3.2 Mandatory SQL rules
| Rule | Detail |
| :--- | :--- |
| Current time | Always `dbo.GetGulfTime()` — never `GETDATE()` (also in column defaults). |
| Optional joins | Use `LEFT JOIN` / **`OUTER APPLY`** for lookups and optional stock rows so records without a match are never dropped. |
| String splitting | Normalize before `dbo.SplitString(@str)`: `REPLACE(REPLACE(REPLACE(@str, CHAR(13), ','), CHAR(10), ','), CHAR(9), ',')`, and `LTRIM(RTRIM(Item))` the results. |
| Margin vs % | Margin (AED) = Selling Price − Cost − Discounts/Fees. Profit % = Profit / Selling Price × 100. Never mix them. |
| VAT | 5 %. Store prices consistently (decide once: inclusive or exclusive) and keep supplier `s_tax_type` (`Inclusive`/`Exclusive`) for purchases. |

---

## 4. Frontend (`mizara-erp.client`)

- **Angular 18.1** (NgModule-based: every component is declared in `app.module.ts`), TypeScript 5.5, RxJS 7.8.
- **UI libs**: Bootstrap 5 + **Gentelella admin theme** (`assets/css/custom.css`), Angular Material 18, Font Awesome **4.7** (`fa fa-*`), Select2 (jQuery), SweetAlert2, AG-Grid Enterprise 32, Chart.js 4, date-fns, ExcelJS / XLSX.
- **Structure** (`src/app/`): `pages/` (one folder per page) · `services/` (`i<name>.service.ts`) · `models/` (`<name>.model.ts`) · `directives/` (`action.renderer.ts`, `buttons.renderer.ts`, `distinct.filter.ts`, `select2.directive.ts`) · `methods/datatable.structure.ts` · `Interceptor/loading.interceptor.ts` · `auth/`, `auth.guard.ts`.
- **Routing**: `app-routing.module.ts` — all authenticated pages are `children` of the `LayoutComponent` route (`path: ''`). Route path = `Menus.m_link`.
- **Interceptors** (registered in `app.module.ts`): `services/auth.interceptor.ts` (adds `Authorization: Bearer <localStorage.token>`, on `401` clears token → `/login`, server errors → `/server-error`) and `LoadingInterceptor` (global spinner). Never bypass them with `fetch`/raw XHR.
- **Session**: JWT in `localStorage.token`; current user in `sessionStorage.user` via `IuserService.getCurrentUser()`.
- **Shared services kept for new modules**: `IReportService` (empty, add report calls), `IExcelService` (formatted `.xlsx` export via ExcelJS), `GridService` (column sizing), `ICommonService` (Gulf-time helper), `SnackBarService`, `ErrorLogService`.
- **Branding**: logo `public/images/mizara-logo.svg` (sidebar, login, forgot pages); page title "Mizara ERP".

### 4.1 Service template (`services/i<name>.service.ts`)
```ts
@Injectable({ providedIn: 'root' })
export class IConstantService {
  private apiUrl = `${environment.serverHostAddress}/api/Constant`;
  constructor(private http: HttpClient) { }

  getConstants(): Observable<AppConstant[]> {
    return this.http.post<AppConstant[]>(`${this.apiUrl}/getConstants`, {});
  }
  createOrUpdateConstant(c: AppConstant): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateConstant`, c);
  }
}
```
- Everything is `http.post`. A bare string body must be sent as `JSON.stringify(key)` with `Content-Type: application/json`.
- Cross-page refresh uses a private `Subject<void>` exposed as `refreshX$` + `refreshX()`.

### 4.2 Model template (`models/<name>.model.ts`)
A `class` (not interface) with the same snake_case fields as the C# model and a constructor that initialises every field (`0`, `''`, `undefined`), so `new Model()` is always safe to bind.

### 4.3 Component standards
- Decorator: `templateUrl` + `styleUrl`; add `providers: [provideNativeDateAdapter()]` when using Material date pickers.
- Fields: `pageLink = '<route>'`, `currentUser = new User()`, `reportParms = new ReportParm()`.
- Constructor: `this.currentUser = this.iuserService.getCurrentUser(); if (this.currentUser.u_id === 0) this.router.navigate(['login']);`
- Subscribe with the **object form** and log non-auth errors centrally:
  ```ts
  this.svc.getX(parms).subscribe({
    next: (data) => { ... },
    error: (error: any) => {
      if (error.status !== 401) {
        this.ierrorLog.createLog(this.pageLink, 'getX', error.message, this.currentUser.u_id);
      }
    }
  });
  ```
- Write results: `res.id > 0` → `snackBarService.showSuccess(...)`, else `snackBarService.showError(res.message)`.
- Unsubscribe long-lived subscriptions in `ngOnDestroy` (a `Subscription` bag).
- Use `declare var $: any;` only for Bootstrap modals and Select2 resets.
- Dates sent to API: `date.toLocaleDateString('en-CA')` (→ `yyyy-MM-dd`), range joined with a comma.

---

## 5. UI Design System (Web)

All screens share one look: Gentelella admin shell (dark sidebar `#2A3F54`, teal accents) with Bootstrap 5 forms and teal-headed AG-Grids. Copy an existing page rather than inventing layout.

### 5.1 Colour tokens
| Token | Hex | Used for |
| :--- | :--- | :--- |
| Sidebar / shell | `#2A3F54` | `.main_container` background |
| Brand teal | `#1ABB9C` | Active/highlight elements, theme accents |
| Brand gold (logo) | `#D4AF37` (gradient `#F3D98B` → `#A8832A`) | Mizara logo; use sparingly for jewellery/luxury accents |
| Grid header teal | `#3bb89f` | `.ag-theme-acmecorp` header background, success snackbar |
| Totals row | `#669999` (white bold text) | Pinned bottom total row in report grids |
| Danger | `#dc3545` / `#d9534f` | Error snackbar / Swal destructive confirm button |
| Warning | `#ffc107` | Warning snackbar (black text) |
| Muted label | `#5a5c69` | `.toggle-text` captions |

### 5.2 Page skeleton (every page)
```html
<div class="right_col" role="main" style="min-height: 100vh;">
  <nav aria-label="breadcrumb">
    <ol class="breadcrumb">
      <li class="breadcrumb-item"><a routerLink="/dashboard">Home</a></li>
      <li class="breadcrumb-item">Reports</li>                       <!-- menu group -->
      <li class="breadcrumb-item active" aria-current="page">Page Title</li>
    </ol>
  </nav>

  <!-- 1. Filter bar (reports) -->
  <div class="row align-items-end mb-3"> ...filters (col-md-2/3/4)... + action buttons </div>
  <hr />

  <!-- 2. Content panel -->
  <div class="x_panel">
    <div class="x_title"><h5 class="mb-0">Section Title</h5><div class="clearfix"></div></div>  <!-- optional -->
    <div class="x_content" style="display: block;"> ...grid / table / form... </div>
  </div>
</div>
```

### 5.3 Filter controls
| Need | Control |
| :--- | :--- |
| Dropdown (supplier, brand, shop …) | `<select appSelect2 id="fltr_<x>" class="form-control" (selectionChanged)="onXChange($event)">` with first option `<option value="0">All</option>`. Reset with `$('#fltr_x').val('0').trigger('change.select2')`. |
| Date range | Material `mat-form-field class="w-100 mb-0"` + `mat-date-range-input` + `mat-date-range-picker` with Cancel/Apply actions, bound to a `FormGroup({ start, end })`. |
| On/off switch | `<mat-slide-toggle>` with a `.toggle-text mb-1` caption that states the current mode ("Showing Pending Only" / "Showing All"). |
| Search / Clear | `<div class="d-flex gap-2">` containing `btn btn-primary` (`fa fa-search` Search) and `btn btn-outline-secondary` (`fa fa-eraser` Clear Filter). Clear resets every filter and re-queries. |

### 5.4 Buttons & icons (Font Awesome 4)
| Action | Class | Icon |
| :--- | :--- | :--- |
| Search | `btn btn-primary` | `fa fa-search` |
| Clear filter | `btn btn-outline-secondary` | `fa fa-eraser` |
| Export to Excel/CSV | `btn btn-outline-secondary pull-right`, `[disabled]="rows.length === 0"` | `fa fa-file-excel-o` |
| Create | `btn btn-warning` | `fa fa-plus` |
| Save (modal) | `btn btn-primary` | — |
| Close (modal) | `btn btn-secondary` `data-dismiss="modal"` | — |
| Edit (grid) | `btn btn-info` | `fa fa-edit` |
| Delete (grid) | `btn btn-danger` | `fa fa-trash` |

### 5.5 AG-Grid standard (reports & lists)
```html
<ag-grid-angular #xGrid class="ag-theme-quartz ag-theme-acmecorp" style="height: 100%; width: 100%;"
  [rowData]="reportdata" [columnDefs]="colDefs" [defaultColDef]="defaultColDef"
  [enableCellTextSelection]="true" [domLayout]="domLayout" [components]="frameworkComponents"
  [pagination]="pagination" [paginationPageSize]="paginationPageSize15"
  [paginationPageSizeSelector]="paginationPageSizeSelector15"
  [pinnedBottomRowData]="pinnedBottomRowData" [getRowStyle]="getRowStyleScheduled"
  (filterChanged)="onFilterChanged()" (gridReady)="onGridReady($event)">
</ag-grid-angular>
```
- Defaults: `defaultColDef = { sortable: true, filter: true, resizable: true }`, `domLayout = 'autoHeight'`, page size `15` with selector `[15, 30, 50, 100]`.
- **Dynamic columns** for SP reports: `applyDistinctFilter(this.dataTableStructure.getDatatableStructure(rows))`, then `.map()` per-column tweaks (pin the key column `pinned: 'left'`; `' On'` columns formatted with date-fns `format(d, 'yyyy-MM-dd hh:mm:ss a')`). `DataTableStructure` auto-formats numbers to 2 decimals with thousands separators when the header contains price/amount/value/rate/cost/commission/fee/profit/due/vat, and trims ISO dates to `yyyy-MM-dd`. Totals skip serial/barcode/phone columns and size/volume/weight/karat/year columns.
- **Distinct (checkbox) filter**: columns whose header is in `distinctColumns` (`directives/distinct.filter.ts` — Category, Sub Category, Brand, Size, Shade, Fragrance Family, Metal, Karat, Shop, Supplier, Payment Mode, …) automatically get `DistinctFilterComponent`. Add new categorical headers to that list instead of writing a custom filter.
- **Totals row**: `getTotalRowData(rows)` sums numeric columns (first non-sum column shows `Total`), rendered via `pinnedBottomRowData`; recompute from `gridApi.forEachNodeAfterFilter` in `onFilterChanged()`; style with `getRowStyleScheduled` (`#669999`, white, bold).
- **Column sizing**: `GridService.resizeGridColumns(api)` inside `setTimeout` (300 ms on grid ready, 100 ms after data load).
- **Row actions**: `cellRenderer: 'actionRenderer'` with `cellRendererParams: { name, action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit', onEdit: (d) => this.onAction('edit', d) }` and `frameworkComponents = { actionRenderer: ActionRendererComponent }`. The renderer hides itself on pinned rows.
- **Export**: `grid.api.exportDataAsCsv({ fileName: 'XReport.csv' })`; show `snackBarService.showError('Grid Not Found')` if the API is missing. Use `IExcelService` (ExcelJS) when formatted `.xlsx` output is required.
- Empty result: clear `reportdata`, `colDefs` and `pinnedBottomRowData`.

### 5.6 Forms, modals & small tables
- **Create/Edit forms** live in a Bootstrap modal (`<div class="modal fade" id="<entity>FormModal">`) opened/closed with `$('#xFormModal').modal('show' | 'hide')`. Title toggles: `{{ x.id ? 'Update X' : 'Create X' }}`. Reference: `pages/suppliers`, `pages/customers`, `pages/shop`.
- **Inline-edit settings tables** (e.g. `pages/constants`) use `table table-bordered table-hover align-middle` inside `.table-responsive`, `form-control-sm` inputs chosen by value type, disabled while saving, saved on `(change)`.
- Empty state: `<div class="mb-2 text-muted">No X configured.</div>`.

### 5.7 Feedback
| Situation | Use |
| :--- | :--- |
| Success / error / warning toast | `SnackBarService.showSuccess / showError / showWarning` (Material snackbar, bottom-centre, 2–3 s) — the default for save/update results. |
| Confirm destructive action, ask for a reason | `Swal.fire({ title, text, icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d9534f' }).then(r => { if (r.isConfirmed) ... })`; use `input: 'textarea'` when a delete reason is required (sales/returns). |
| Loading | Automatic via `LoadingInterceptor` + `pages/loading-spinner` — don't add per-page spinners for HTTP calls. |

### 5.8 Charts (Chart.js 4)
- **Live today**: the dashboard is the AI assistant (`pages/chat`), which renders AI-generated charts with Chart.js (`drawChart`) and a custom canvas chart (`pages/canvas`, `<app-canvas [config]>`).
- **Report + chart pattern** (`docs/reference-patterns/report-with-charts/`): a **Tabular / Graph** toggle above the grid; graph types `bar-compare`, `line-trend`, `pie`, `doughnut` by category/brand; a **Top N** limit selector; **Download PNG** via `chartInstance.toBase64Image()`; KPI summary cards (latest period total, best period). Always `destroy()` the previous `Chart` instance before re-rendering and in `ngOnDestroy`; render inside `setTimeout(…, 100)` after switching to the graph view so the canvas exists.
- Use the colour tokens in §5.1; import with `import Chart from 'chart.js/auto';`.

---

## 6. Mobile App (`mizara-erp.mobile.app`)

- Flutter 3.x, Dart `^3.11.3`; deps: `provider`, `http`, `shared_preferences`, `intl`. Dart package name `erp_mobile_app`; app id `com.mizara.erp_mobile_app` (Android/Linux), `com.mizara.erpMobileApp` (iOS/macOS); display name "Mizara ERP".
- **Structure** (`lib/`): `core/constants/api_constants.dart` · `core/services/` (`api_service.dart`, `storage_service.dart`, `navigation_service.dart`) · `core/theme/app_theme.dart` · `core/utils/jwt_helper.dart` · `models/` (`user`, `menu`, `chat`) · `providers/` (`auth`, `chat`) · `screens/` (`splash`, `auth`, `dashboard`, `menu`, `chat` (+ `widgets/ai_chart_widget.dart`, `ai_table_widget.dart`), `settings`).
- **Dashboard**: bottom navigation *Dashboard / Menus*, AI Assistant FAB, quick-workflow tiles and a placeholder card where shop KPIs will go.
- **Networking**: always through `ApiService` (attaches `Authorization: Bearer` + `X-Mobile-Key`). Endpoints are constants in `ApiConstants` (`/api/Login/getlogin`, `/api/Menu/getMenusByRole`, `/api/Chat/ask`, …). `ApiConstants.mobileApiKey` must equal the server's `MobileApp:ApiKey`.
- **Server selection**: default `defaultProductionUrl` (placeholder until deployed); Settings can switch to `https://localhost:7299` or emulator `https://10.0.2.2:7299`.
- **State**: one `ChangeNotifier` provider per feature, registered in `main.dart`; screens consume via `Provider`/`Consumer`.
- **Design tokens** (`AppTheme`, Material 3, Roboto): primary `#0F766E` (teal 700), primaryLight `#14B8A6`, primaryDark `#115E59`, accent `#059669`; background `#F8FAFC`, surfaceMuted `#F1F5F9`, border `#E2E8F0`; text `#0F172A` / `#64748B` / `#94A3B8`; success `#10B981`, warning `#F59E0B`, danger `#EF4444`, info `#3B82F6`. Logo: `assets/images/mizara-logo.png`.
- **Responsiveness**: amounts and labels must wrap or scale (`Wrap`, `Flexible`, `FittedBox`) — never overlap on narrow screens. Report screens follow *list screen → details screen* pairs.

---

## 7. Critical Business Rules
1. **Time** — `dbo.GetGulfTime()` only.
2. **Margin (AED) ≠ Profit %** — see §3.2.
3. **Deletes are audited** — sales and returns must be deleted with a reason and a JSON snapshot so they can be recovered.
4. **Configurable values** (cut-off dates, thresholds, loyalty rates) belong in `dbo.Constants`, read by key — do not hard-code them in SPs or the UI.
5. **Permissions** — sensitive actions (see cost, big discounts, delete old sales) are `Option` menus checked with `fn_hasOption`.

---

## 8. New Feature Recipe (end-to-end checklist)

Example: a new report "Sales Report".
1. **SQL** — `db/create_sales_report.sql`: `CREATE OR ALTER PROC dbo.getSalesReport` (human-readable aliases, `GetGulfTime`, safe defaults) + `Menus`/`RoleMenu` registration with `m_link = 'sales-report'`.
2. **Model** — reuse `ReportParms`; add fields to both C# and TS models only if needed.
3. **Service interface** — `DataTable getSalesReport(ReportParms reportParms);` in `Services/IReport.cs`.
4. **Repository** — ADO.NET implementation in `Repository/ReportRepository.cs` (§2.3 B).
5. **Controller** — `[HttpPost("getSalesReport")] [Authorize]` in `ReportController.cs` (§2.4), returning the converted list.
6. **DI** — only for a new interface: `AddTransient<IX, XRepository>()` in `Program.cs` (and `DbSet` in `DBContext.cs` for typed EF results).
7. **Angular service** — `getSalesReport(parms: ReportParm): Observable<any[]>` in `services/ireport.service.ts`.
8. **Page** — `pages/sales-report/sales-report.component.{ts,html,css}` using §5.2–5.5 (and §5.8 for charts); declare in `app.module.ts`; add `{ path: 'sales-report', component: SalesReportComponent }` under the Layout children in `app-routing.module.ts`.
9. **Verify** — `dotnet build`, `npx ng build`, run the SQL script, check menu visibility for the role.

For a CRUD entity (e.g. Products): copy `pages/suppliers` (grid + modal form) and `SupplierController` / `ISupplier` / `SupplierRepository` (§2.3 A).

---

## 9. AI Token-Reduction Domain Index (Quick File Map)

Paths: controllers `Mizara-Erp.Server/Controllers/`, interfaces `Mizara-Erp.Server/Services/`, repositories `Mizara-Erp.Server/Repository/`, pages `mizara-erp.client/src/app/pages/`, scripts `db/`.

| Business Domain | Controller | Service / Repository | Angular Page(s) (route) | SQL Script(s) |
| :--- | :--- | :--- | :--- | :--- |
| **Users, Roles & Menus** | `UserController`, `RoleController`, `MenuController`, `LoginController` | `IUser`, `IRole`, `IMenu`, `IRoleMenu`, `ILogin`, `IJwtAuthManager`, `IMail` | `users/` (`users`), `role/` (`roles`), `menu/` (`menus`), `menu.allocation/` (`menuallocation`), `login/`, `forgot-password/`, `forgot-username/` | `FORGOT_PASSWORD_RESET.sql` |
| **Master Data & Brands** | `MasterDataController`, `MakeController` | `IMasterData`, `IMake` | `master-data/` (`master-data`), `make/` (`make`) | — |
| **Partners & Locations** | `SupplierController`, `CustomerController`, `ShopController`, `CountryCodeController` | `ISupplier`, `ICustomer`, `IShop`, `ICountryCode` | `suppliers/`, `customers/`, `shop/` (`shops`), `country.codes/` (`country-codes`) | — |
| **Constants (Config)** | `ConstantController` | `IAppConstant` / `AppConstantRepository` | `constants/` | `create_constants.sql` |
| **Reports (empty shell)** | `ReportController` | `IReport` / `ReportRepository` | — (`services/ireport.service.ts`) | — |
| **AI Assistant & Charts** | `ChatController`, `AiRuleController`, `TableDetailController` | `IChat`, `IAIService` / `AIRepository`, `IAiRule`, `ITableDetail` | `dashboard/` → `chat/` + `canvas/`, `ai-rules/`, `ai.table.info/` (`table-details`) | — |
| **Error Logging** | `ErrorLogController` | `IErrorLog` | `error.log/` (`error-logs`; written by every page's `createLog`) | — |
| **Shell** | — | — | `layout/` (header, sidebar, topnav, footer), `dashboard/`, `home/`, `loading-spinner/`, `server.error/` | — |
| **Mobile App** | `LoginController`, `MenuController`, `ChatController` | — | `mizara-erp.mobile.app/lib/screens/*` | — |

> The AI assistant's SQL prompt describes the business in `ChatController` (`business_context`) — update it when the shop tables exist, and fill `AiRules` / `TableDetails` so it knows the new schema.

---

## 10. Reference patterns (`docs/reference-patterns/`)

Copies of model pages from the original laptop ERP. **They are not compiled and reference services/models that no longer exist** — read them for technique, then build the shop version with the current services.

| Folder | Shows | Use it for |
| :--- | :--- | :--- |
| `report-with-charts/` | Monthly variance report: month-range filter, dynamic month columns, Tabular/Graph toggle, Chart.js bar/line/pie/doughnut, Top-N, PNG download, KPI cards + its SP | Sales dashboard, monthly sales by brand/category |
| `dynamic-grid-report/` | Report page driven by a `DataTable` SP: filter bar, date-range picker, slide toggle, distinct filters, pinned totals, CSV export + its SP | Any shop report |
| `master-detail-transaction/` | Sales order: header + lines entry, edit, post, multi-select delete with reason + delete/recover SPs | Sales invoice / POS, purchase, returns |

The full original source (all controllers, SPs and pages) remains in `c:\Users\HabeebRahman\source\repos\ERP` and its git history.

---

## 11. Roadmap — shop modules to build next

| Module | Suggested tables | Notes |
| :--- | :--- | :--- |
| **Products** | `Products` (`pr_`: sku, barcode, name, brand → `Make`, category/sub-category → `MasterData`, unit, size/volume (ml/g), shade, cost, selling price, VAT, reorder level, active) + `ProductPriceHistory` | Jewellery attributes (metal, karat, weight, stone) and perfume attributes (fragrance family, gender) as nullable columns or `MasterData` lookups. |
| **Purchasing** | `PurchaseOrders` / `PurchaseOrderDetails`, goods receipt | Quantity-based; optional batch & expiry for cosmetics. |
| **Sales / POS** | `SalesInvoices` / `SalesInvoiceDetails`, payments (`PaymentMode`), discounts | Barcode scan, receipt print (QuestPDF is already referenced), delete-with-reason + recover. |
| **Returns** | `SalesReturns` / `SalesReturnDetails`, purchase returns | |
| **Stock** | `StockLedger` (every movement: purchase, sale, return, transfer, adjustment) + current stock per product/shop | Stock transfer between shops, stock take/adjustment, low-stock alert using reorder level. |
| **Reports & dashboard** | SPs only | Daily sales, sales by brand/category, profit, stock value, slow movers, expiry; web dashboard + mobile KPI cards (§5.8). |

---

## 12. Common Commands

```bash
# Backend
dotnet build Mizara-Erp.Server/Mizara-Erp.Server.csproj
dotnet run   --project Mizara-Erp.Server/Mizara-Erp.Server.csproj      # also starts the SPA proxy

# Frontend
cd mizara-erp.client && npm install
cd mizara-erp.client && npm start                                # https://localhost:4200
cd mizara-erp.client && npx ng build                             # type-check / prod build

# Mobile
cd mizara-erp.mobile.app && flutter pub get
cd mizara-erp.mobile.app && flutter analyze && flutter test
cd mizara-erp.mobile.app && flutter run
cd mizara-erp.mobile.app && flutter build apk --release
```
