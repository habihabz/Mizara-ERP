# AI Assistant Instructions & Project Guidelines

> **MANDATORY INSTRUCTION FOR ALL AI SESSIONS**:
> Always read [docs/PROJECT_CONTEXT.md](docs/PROJECT_CONTEXT.md) at the beginning of any requirement or task to fully understand the project context, file mapping, and business logic before making changes.

**Mizara ERP** manages a fancy store selling jewellery, cosmetics and perfume. It was created from the T-Comp laptop ERP as a template: the architecture, coding style, UI design system, grids, charts and AI assistant are kept; laptop/Noon modules were removed. Products, purchasing, sales/POS and stock are still to be built (roadmap: PROJECT_CONTEXT §11).

---

## 1. Golden Rules for Requirements & Feature Changes

When working on any requirement, bug fix, or feature addition in this repository, **you must follow the established architecture, standards, and methods**:

### Backend (.NET 8 — `Mizara-Erp.Server`, namespace `Mizara_Erp.Server`)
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
- **Current Time**: Always use `dbo.GetGulfTime()`, NEVER `GETDATE()`.
- **Optional Joins**: Use `LEFT JOIN` / `OUTER APPLY` for lookups and optional stock rows so records are never dropped.
- **Naming**: Tables PascalCase plural, columns `<prefix>_<snake_case>`, PK `<prefix>_id IDENTITY`, flags `*_yn` `'Y'/'N'`, SPs camelCase verb-first (`getX`, `createOrUpdateX`, `deleteX`), functions `fn_x`. Keep legacy names (`m_parrent`).
- **Write SP Result**: Return one row `SELECT <id> AS id, '<message>' AS message` (`id > 0` success, `0` failure) — maps to `DbResult`. Deletes of sales/returns go through JSON-snapshot history tables so they can be recovered.
- **Permissions**: Fine-grained options are `Menus` rows with `m_type = 'Option'`; check them with `dbo.fn_hasOption(@user, 'Key') = 'Y'`.
- **String Splitting**: Before passing comma/newline-delimited strings to `dbo.SplitString(@str)`, normalize carriage returns, newlines, and tabs: `REPLACE(REPLACE(REPLACE(@str, CHAR(13), ','), CHAR(10), ','), CHAR(9), ',')`.
- **Configurable values** go in `dbo.Constants`, read by key.

### Frontend (Angular 18 — `mizara-erp.client`)
- **Component Design**: Follow Angular 18 standards; adhere to existing patterns in `src/app/pages/`.
- **Data Grids**: Use **AG-Grid Enterprise** (`ag-grid-angular`) for tabular reports, matching the configuration styles used across the project.
- **Charts**: Chart.js 4 following [docs/PROJECT_CONTEXT.md §5.8](docs/PROJECT_CONTEXT.md#58-charts-chartjs-4) (Tabular/Graph toggle, destroy before re-render, PNG download).
- **UI & Alerts**: Use **Bootstrap 5**, **Angular Material**, and **SweetAlert2** (`Swal.fire(...)`) for user feedback/dialogs.
- **State & HTTP**: Use RxJS observables and inject shared services; never bypass HTTP interceptors.
- **UI Design**: Follow the **UI Design System** in [docs/PROJECT_CONTEXT.md §5](docs/PROJECT_CONTEXT.md#5-ui-design-system-web): `right_col` page shell + breadcrumb, filter bar, `x_panel`, `ag-theme-quartz ag-theme-acmecorp` grids with `#669999` pinned totals row, Font Awesome 4 icons, `SnackBarService` for toasts and SweetAlert2 for confirmations.
- **New Pages**: Declare in `app.module.ts`, add the route under the `LayoutComponent` children, and register the menu in SQL (`Menus` + `RoleMenu`, `m_link` = route path). Full checklist: [docs/PROJECT_CONTEXT.md §8](docs/PROJECT_CONTEXT.md#8-new-feature-recipe-end-to-end-checklist).
- **Reference patterns**: `docs/reference-patterns/` holds (non-compiled) model pages from the original ERP — report with charts, dynamic grid report, master-detail transaction.

### Mobile App (Flutter — `mizara-erp.mobile.app`)
- **State Management**: Use `Provider`.
- **API Calls**: Route requests through `ApiService` so that `Authorization: Bearer <token>` and `X-Mobile-Key` are automatically attached.
- **UI Responsiveness**: Design layouts that wrap or adjust amounts dynamically based on screen width; prevent text or number overlapping on small screens.
- **Default Server**: Default to the production endpoint (`ApiConstants.defaultProductionUrl`); allow switching to test/localhost in settings.

---

## 2. Token Reduction Checklist
- **Never grep or scan the entire repository blindly.**
- Consult the **AI Token-Reduction Domain Index** in [docs/PROJECT_CONTEXT.md §9](docs/PROJECT_CONTEXT.md#9-ai-token-reduction-domain-index-quick-file-map) to immediately locate the target files for any domain.
- When you add a controller, page, SQL script or convention, update `docs/PROJECT_CONTEXT.md` in the same change so it never goes stale.
