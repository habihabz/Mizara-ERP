# Project Context & Coding Standards Rule

At the start of every requirement read [docs/context/README.md](../../docs/context/README.md) (one-page index) and [AGENTS.md](../../AGENTS.md), then read **only** the 1–2 topic files the index points to for the task.

### Mandatory Rules for Every Feature & Modification:
1. **Understand Project Context First** (from `docs/context/`):
   - Files for a module → [file-map.md](../../docs/context/file-map.md)
   - Tables / columns / SPs → [database-schema.md](../../docs/context/database-schema.md)
   - Domain logic → [business-rules.md](../../docs/context/business-rules.md)
2. **Follow Existing Architectural Patterns**:
   - **Backend**: Controller -> `IServices.cs` -> `Repository.cs`. Use EF Core for standard models, ADO.NET with stored procedures returning `DataTable` for complex/bulk operations. Preserve JWT and `X-Mobile-Key` authentication. ([architecture.md](../../docs/context/architecture.md))
   - **Database**: Always use `dbo.GetGulfTime()`, `LEFT JOIN`/`OUTER APPLY` for optional joins, and comma-delimited string sanitization. ([database-rules.md](../../docs/context/database-rules.md))
   - **Frontend**: Angular 18 (NgModule), AG-Grid Enterprise, **Bootstrap 4.3.1** classes, SweetAlert2. ([frontend.md](../../docs/context/frontend.md))
   - **Mobile**: Flutter with Provider, centralized `ApiService` with required headers, responsive wrapping for financial amounts. ([mobile.md](../../docs/context/mobile.md))
3. **Avoid Token Waste**:
   Never scan the repo or read every context file. For a new CRUD screen copy the Employees files in [recipes.md](../../docs/context/recipes.md). Update the matching `docs/context/` file in the same change.
