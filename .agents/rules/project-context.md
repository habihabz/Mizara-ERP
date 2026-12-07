# Project Context & Coding Standards Rule

Always consult [docs/PROJECT_CONTEXT.md](../../docs/PROJECT_CONTEXT.md) and [AGENTS.md](../../AGENTS.md) at the start of every requirement before exploring files or making changes.

### Mandatory Rules for Every Feature & Modification:
1. **Understand Project Context First**:
   Read [docs/PROJECT_CONTEXT.md](../../docs/PROJECT_CONTEXT.md) to understand domain logic, file maps, and data relationships.
2. **Follow Existing Architectural Patterns**:
   - **Backend**: Controller -> `IServices.cs` -> `Repository.cs`. Use EF Core for standard models, ADO.NET with stored procedures returning `DataTable` for complex/bulk operations. Preserve JWT and `X-Mobile-Key` authentication.
   - **Database**: Always use `dbo.GetGulfTime()`, `LEFT JOIN`/`OUTER APPLY` for optional joins, and comma-delimited string sanitization.
   - **Frontend**: Angular 18 standards, AG-Grid Enterprise, Bootstrap 5, and SweetAlert2.
   - **Mobile**: Flutter with Provider, centralized `ApiService` with required headers, responsive wrapping for financial amounts.
3. **Avoid Token Waste**:
   Use the **Domain Index Table** in [PROJECT_CONTEXT.md](../../docs/PROJECT_CONTEXT.md#9-ai-token-reduction-domain-index-quick-file-map) to jump directly to the relevant files instead of scanning directories.
