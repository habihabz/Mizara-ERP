# Recipes — how to add a feature

## A. New CRUD screen (canonical example: Employees) — don't read other modules
Copy these files and rename `Employee`/`employee`/`e_`:

| Layer | File | Notes |
| :--- | :--- | :--- |
| SQL | `db/create_employees.sql` | table (`IF OBJECT_ID … IS NULL`), `getXs` / `getX @id` (LEFT JOIN lookups + `_name` columns), `createOrUpdateX` (validates; `0`+message on failure, new id on success), `deleteX`, MasterData seed, `Menus` + `RoleMenu` (role 1) |
| Model (C#) | `Mizara-Erp.Server/Models/Employee.cs` | lookup ids `int?`, dates `DateTime?`, `*_name` display fields; add `DbSet` in `DBContext.cs` |
| Interface | `Mizara-Erp.Server/Services/IEmployee.cs` | 4 methods |
| Repository | `Mizara-Erp.Server/Repository/EmployeeRepository.cs` | typed `SqlParameter` helper (empty dates/decimals → NULL); positional `EXEC` = SP param order |
| Controller | `Mizara-Erp.Server/Controllers/EmployeeController.cs` | 4 `[HttpPost] [Authorize]` actions; DI line in `Program.cs` |
| TS model | `mizara-erp.client/src/app/models/employee.model.ts` | dates `string \| null` |
| TS service | `mizara-erp.client/src/app/services/iemployee.service.ts` | `''` dates → `null`; `refreshX$` subject |
| Page | `mizara-erp.client/src/app/pages/employees/employees.component.{ts,html,css}` | grid + status filter + export, modal form with sections, Select2 lookups (`setSelect2Values()`), Swal delete confirm |
| Wiring | `app.module.ts` declarations, `app-routing.module.ts` Layout child | route = `m_link` |

## B. New report (example "Sales Report")
1. **SQL** `db/create_sales_report.sql`: `CREATE OR ALTER PROC dbo.getSalesReport` (readable aliases, `GetGulfTime`, safe defaults) + menu registration `m_link = 'sales-report'`.
2. **Model**: reuse `ReportParms` (add fields to C# and TS only if needed).
3. **Interface**: `DataTable getSalesReport(ReportParms p);` in `Services/IReport.cs`.
4. **Repository**: ADO.NET → DataTable in `Repository/ReportRepository.cs` ([architecture.md](architecture.md) §Data access B).
5. **Controller**: `[HttpPost("getSalesReport")] [Authorize]` in `ReportController.cs`, return converted list.
6. **DI**: only for a new interface (+ `DbSet` for typed EF results).
7. **Angular service**: `getSalesReport(p: ReportParm): Observable<any[]>` in `services/ireport.service.ts`.
8. **Page**: `pages/sales-report/` using [frontend.md](frontend.md) skeleton + grid (+ charts); declare in `app.module.ts`; route under Layout.
9. **Verify**: `dotnet build`, `npx ng build`, run the SQL script, check menu for the role.

## C. Reference patterns (`docs/reference-patterns/`, NOT compiled — technique only)
| Folder | Shows | Use for |
| :--- | :--- | :--- |
| `report-with-charts/` | Month-range filter, dynamic month columns, Tabular/Graph toggle, Chart.js, Top-N, PNG, KPI cards + SP | Sales dashboard, monthly sales by brand/category |
| `dynamic-grid-report/` | DataTable SP report: filter bar, date range, slide toggle, distinct filters, totals, CSV + SP | Any shop report |
| `master-detail-transaction/` | Sales order header + lines, edit, post, multi-delete with reason + delete/recover SPs (57 KB ts — read only the part you need) | POS / sales invoice, purchase, returns |

Full original source: `c:\Users\HabeebRahman\source\repos\ERP`.

## Done checklist
- [ ] Update [file-map.md](file-map.md) (new controller/page/script row)
- [ ] Update [database-schema.md](database-schema.md) (new table/SPs)
- [ ] Update [business-rules.md](business-rules.md) if there are new rules
