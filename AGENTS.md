# AI Assistant Instructions & Project Guidelines

> **MANDATORY INSTRUCTION FOR ALL AI SESSIONS**:
> For **every** prompt, before exploring any code, pick the 1–2 files below that match the task and read only those. Never read all of them, never scan the repo.
>
> | Task is about… | Read |
> | :--- | :--- |
> | Where a module's files are | [docs/context/file-map.md](docs/context/file-map.md) |
> | Tables, columns, SP / function names | [docs/context/database-schema.md](docs/context/database-schema.md) |
> | Writing SQL (naming, rules, script layout, menus) | [docs/context/database-rules.md](docs/context/database-rules.md) |
> | Module behaviour (HR, cash, bank, purchase money, roadmap) | [docs/context/business-rules.md](docs/context/business-rules.md) |
> | Backend layering, templates, config, security | [docs/context/architecture.md](docs/context/architecture.md) |
> | Angular code, page layout, grids, charts | [docs/context/frontend.md](docs/context/frontend.md) |
> | Flutter apps (staff ERP app, customer shop app) | [docs/context/mobile.md](docs/context/mobile.md) |
> | Windows desktop app (Electron) | [docs/context/desktop.md](docs/context/desktop.md) |
> | Public shop website (mizarafancy.com) | [docs/context/website.md](docs/context/website.md) |
> | Online shop (shop.mizarafancy.com, storefront + store API) | [docs/context/shop.md](docs/context/shop.md) |
> | New CRUD screen or report (step-by-step) | [docs/context/recipes.md](docs/context/recipes.md) |
>
> If the user names the exact file, skip the docs and open that file. After adding a table, SP, controller, page or rule, update the matching `docs/context/` file in the same change.

**Mizara ERP** manages a fancy store selling jewellery, cosmetics and perfume. It was created from the T-Comp laptop ERP as a template: the architecture, coding style, UI design system, grids, charts and AI assistant are kept; laptop/Noon modules were removed. Products, purchasing, sales/POS and stock are still to be built (roadmap: [docs/context/business-rules.md](docs/context/business-rules.md)).

---

## 1. Golden Rules for Requirements & Feature Changes

When working on any requirement, bug fix, or feature addition in this repository, **you must follow the established architecture, standards, and methods**:

### Backend (.NET 10 — `Mizara-Erp.Server`, namespace `Mizara_Erp.Server`)
- **Architecture Pattern**: Maintain strict 3-tier layering: `Controller` -> `Service Interface (IServices.cs)` -> `Repository Implementation (Repository.cs)`.
- **Database Access**:
  - Use **EF Core `DBContext`** for standard CRUD entities.
  - Use **ADO.NET (`SqlConnection` / `SqlCommand`)** executing Stored Procedures returning `DataTable` for complex reporting, bulk transactions, or performance-critical queries.
  - CRUD stored procedures are called with `db.Set<T>().FromSqlRaw("EXEC dbo.sp @p...")`; write operations return `DbResult { id, message }`.
- **API Conventions**: `[Route("api/[controller]")]`, every action is `[HttpPost("camelCaseName")]` with `[FromBody]` input; register `I<Name>` → `<Name>Repository` as `AddTransient` in `Program.cs`.
- **Authentication**:
  - Always preserve JWT authentication (`[Authorize]`). The signing key comes from `Jwt:Key` in configuration — never hard-code it.
  - Mobile endpoints must accept/validate the `X-Mobile-Key` header (value = `MobileApp:ApiKey` in `appsettings.json`).
- **Error Handling**: Use `try/catch` blocks returning consistent JSON responses or `ActionResult` (`Ok()`, `BadRequest()`).

### Database (SQL Server — `db/`)
- **Current Time**: Always use `dbo.GetGulfTime()` (legacy name: it returns **India time**, IST UTC+5:30, same as `dbo.GetIndiaTime()`), NEVER `GETDATE()`. In C# use `IndiaTime.Now` / `IndiaTime.Today`, never `DateTime.Now`.
- **Optional Joins**: Use `LEFT JOIN` / `OUTER APPLY` for lookups and optional stock rows so records are never dropped.
- **Naming**: Tables PascalCase plural, columns `<prefix>_<snake_case>`, PK `<prefix>_id IDENTITY`, flags `*_yn` `'Y'/'N'`, SPs camelCase verb-first (`getX`, `createOrUpdateX`, `deleteX`), functions `fn_x`. Keep legacy names (`m_parrent`).
- **Write SP Result**: Return one row `SELECT <id> AS id, '<message>' AS message` (`id > 0` success, `0` failure) — maps to `DbResult`. Deletes of sales/returns go through JSON-snapshot history tables so they can be recovered.
- **Permissions**: Fine-grained options are `Menus` rows with `m_type = 'Option'`; check them with `dbo.fn_hasOption(@user, 'Key') = 'Y'`.
- **String Splitting**: Before passing comma/newline-delimited strings to `dbo.SplitString(@str)`, normalize carriage returns, newlines, and tabs: `REPLACE(REPLACE(REPLACE(@str, CHAR(13), ','), CHAR(10), ','), CHAR(9), ',')`.
- **Configurable values** go in `dbo.Constants`, read by key.

### Frontend (Angular 18 — `mizara-erp.client`)
- **Component Design**: Follow Angular 18 standards; adhere to existing patterns in `src/app/pages/`.
- **Data Grids**: Use **AG-Grid Enterprise** (`ag-grid-angular`) for tabular reports, matching the configuration styles used across the project.
- **Charts**: Chart.js 4 following [docs/context/frontend.md](docs/context/frontend.md) "Charts" (Tabular/Graph toggle, destroy before re-render, PNG download).
- **UI & Alerts**: Use **Bootstrap 4.3.1 CSS classes** (see [docs/context/frontend.md](docs/context/frontend.md) — BS5-only classes do not apply), **Angular Material**, and **SweetAlert2** (`Swal.fire(...)`) for user feedback/dialogs.
- **State & HTTP**: Use RxJS observables and inject shared services; never bypass HTTP interceptors.
- **UI Design**: Follow the **UI Design System** in [docs/context/frontend.md](docs/context/frontend.md): `right_col` page shell + breadcrumb, filter bar, `x_panel`, `ag-theme-quartz ag-theme-acmecorp` grids with `#669999` pinned totals row, Font Awesome 4 icons, `SnackBarService` for toasts and SweetAlert2 for confirmations.
- **New Pages**: Declare in `app.module.ts`, add the route under the `LayoutComponent` children, and register the menu in SQL (`Menus` + `RoleMenu`, `m_link` = route path). Full checklist: [docs/context/recipes.md](docs/context/recipes.md).
- **Reference patterns**: `docs/reference-patterns/` holds (non-compiled) model pages from the original ERP — report with charts, dynamic grid report, master-detail transaction.

### Desktop App (Electron — `mizara-erp.desktop`)
- **Web and desktop share one codebase**: the desktop app opens the deployed Angular app, so every screen or feature change is made **once** in `mizara-erp.client` (plus API/DB) and reaches web and desktop together after `deploy/publish.ps1`. Never duplicate pages in `mizara-erp.desktop`.
- Desktop-specific UI: branch in Angular on `window.mizaraDesktop?.isDesktop`. Only window, menu, offline-page and installer changes go in `mizara-erp.desktop` (bump its `version`, `npm run dist`). Details: [docs/context/desktop.md](docs/context/desktop.md).

### Mobile Apps (Flutter — two separate apps)
- **Staff app `mizara-erp.mobile.app`** (dashboard, purchase entry, menus, AI): route requests through `ApiService` so that `Authorization: Bearer <token>` and `X-Mobile-Key` are automatically attached. Default to the production endpoint (`ApiConstants.defaultProductionUrl`); allow switching to test/localhost in settings.
- **Customer app `mizara-shop.mobile.app`** (shop, cart, checkout, orders): talks only to `https://shop.mizarafancy.com` `/api/Store/*` + `/api/Public/*` through `Api` (customer `mz_c` session in secure storage). **Never** put the staff mobile key, JWT or any other ERP endpoint in it.
- **State Management**: Use `Provider` in both.
- **UI Responsiveness**: Design layouts that wrap or adjust amounts dynamically based on screen width; prevent text or number overlapping on small screens.

---

## 2. Token Reduction Checklist
- **Never grep or scan the entire repository blindly.**
- Locate files with [docs/context/file-map.md](docs/context/file-map.md); look up tables/columns/SPs in [docs/context/database-schema.md](docs/context/database-schema.md) instead of opening SQL scripts.
- Search large files (`db/create_cash_management.sql`, reference-pattern components) by name; don't read them whole.
- When you add a table, SP, controller, page, rule or convention, update the matching file in `docs/context/` in the same change so it never goes stale.
