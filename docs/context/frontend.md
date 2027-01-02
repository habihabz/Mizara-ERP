# Frontend & UI Design System (`mizara-erp.client`)

## Stack
- **Angular 18.1, NgModule-based** (declare every component in `app.module.ts`), TypeScript 5.5, RxJS 7.8.
- **Bootstrap 4.3.1 CSS** (`assets/vendors/bootstrap` via `angular.json`; npm bootstrap@5 is NOT used for styles). Use BS4 classes: `text-right`, `ml-2`, `input-group-prepend/append`, `badge-success`, `custom-select`. BS5-only (`text-end`, `ms-*`, `g-*`, `form-select`, `fw-bold`) do nothing.
- Gentelella admin theme (`assets/css/custom.css`), Angular Material 18, Font Awesome **4.7** (`fa fa-*`), Select2 (jQuery), SweetAlert2, AG-Grid Enterprise 32, Chart.js 4, date-fns, ExcelJS / XLSX.

## Structure (`src/app/`)
`pages/` (one folder per page) · `services/i<name>.service.ts` · `models/<name>.model.ts` · `directives/` (`action.renderer.ts`, `buttons.renderer.ts`, `distinct.filter.ts`, `select2.directive.ts`, `date-range.directive.ts` — `<input appDateRange [from] [to] (rangeChanged)>` emits `{from, to}` as `yyyy-MM-dd`) · `methods/datatable.structure.ts` · `Interceptor/loading.interceptor.ts` · `auth/`, `auth.guard.ts`.
- **Routing**: `app-routing.module.ts` — authenticated pages are `children` of the `LayoutComponent` route (`path: ''`). Route path = `Menus.m_link`.
- **Shell**: `LayoutComponent` puts the sidebar state class on the real `<body>` (`nav-md` = wide, `nav-sm` = 70px icons; the top-bar ☰ swaps them). Never add `<html>`/`<body>` tags inside a component template. The home page (`dashboard`) is blank. The AI Assistant is a chat-bot popup in the layout (`<app-chat [compact]="true">`), opened by the top-bar **Ask AI** button through `ChatPanelService`. It stays alive once opened, so the conversation survives page changes, and Esc closes it.
- **Interceptors**: `services/auth.interceptor.ts` (adds Bearer from `localStorage.token`; 401 → `/login`; server errors → `/server-error`) and `LoadingInterceptor` (global spinner). Never bypass with `fetch`/XHR.
- **Session**: JWT in `localStorage.token`; user in `sessionStorage.user` via `IuserService.getCurrentUser()`.
- **Shared services**: `IReportService`, `IExcelService` (formatted xlsx), `GridService` (column sizing), `ICommonService` (`convertToGulfTime` formats in India time), `SnackBarService`, `ErrorLogService`.
- Branding (`public/images/`, made from the brand logo; green `#07533D`, gold `#CFA86E`): `mizara-logo.png` full colour for light backgrounds (login, forgot pages), `mizara-logo-light.png` white + gold for dark backgrounds (sidebar), `mizara-icon.png` square 512 px, `favicon.ico`. Title "Mizara ERP".

## Service template
```ts
@Injectable({ providedIn: 'root' })
export class IConstantService {
  private apiUrl = `${environment.serverHostAddress}/api/Constant`;
  constructor(private http: HttpClient) { }
  getConstants(): Observable<AppConstant[]> { return this.http.post<AppConstant[]>(`${this.apiUrl}/getConstants`, {}); }
  createOrUpdateConstant(c: AppConstant): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateConstant`, c); }
}
```
- Everything is `http.post`. Bare string body: `JSON.stringify(key)` + `Content-Type: application/json`.
- Convert `''` dates → `null` before POST (else API 400).
- Cross-page refresh: private `Subject<void>` exposed as `refreshX$` + `refreshX()`.

## Model template
A `class` (not interface) with the same snake_case fields as C#, constructor initialising every field (`0`, `''`, `undefined`); dates `string | null`.

## Component standards
- `templateUrl` + `styleUrl`; `providers: [provideNativeDateAdapter()]` for Material date pickers.
- Fields: `pageLink = '<route>'`, `currentUser = new User()`, `reportParms = new ReportParm()`.
- Constructor: `this.currentUser = this.iuserService.getCurrentUser(); if (this.currentUser.u_id === 0) this.router.navigate(['login']);`
- Subscribe with object form; log non-auth errors:
  ```ts
  this.svc.getX(p).subscribe({
    next: (data) => { ... },
    error: (error: any) => { if (error.status !== 401) this.ierrorLog.createLog(this.pageLink, 'getX', error.message, this.currentUser.u_id); }
  });
  ```
- Write result: `res.id > 0` → `snackBarService.showSuccess(...)` else `showError(res.message)`.
- Unsubscribe in `ngOnDestroy`. `declare var $: any;` only for Bootstrap modals and Select2.
- Dates to API: `date.toLocaleDateString('en-CA')` (`yyyy-MM-dd`), ranges joined by comma.

---

## UI design system
Gentelella shell (dark sidebar `#2A3F54`, teal accents), Bootstrap 4 forms, teal-headed AG-Grids. **Copy an existing page rather than inventing layout.**

### Colours
| Token | Hex | Use |
| :--- | :--- | :--- |
| Shell | `#2A3F54` | sidebar / `.main_container` |
| Brand teal | `#1ABB9C` | highlights |
| Brand green | `#07533D` (deep `#043325`) | Mizara logo text; website, coming-soon page and desktop offline page |
| Brand gold | `#CFA86E` (light `#E8CF9F`, dark `#A9844A`) | Mizara logo leaves/swoosh, sparing luxury accents |
| Grid header | `#3bb89f` | `.ag-theme-acmecorp` header, success snackbar |
| Totals row | `#669999` white bold | pinned bottom row |
| Danger | `#dc3545` / `#d9534f` | error snackbar / Swal delete |
| Warning | `#ffc107` | warning snackbar |
| Muted label | `#5a5c69` | `.toggle-text` |

### Page skeleton
```html
<div class="right_col" role="main" style="min-height: 100vh;">
  <nav aria-label="breadcrumb"><ol class="breadcrumb">
    <li class="breadcrumb-item"><a routerLink="/dashboard">Home</a></li>
    <li class="breadcrumb-item">Reports</li>
    <li class="breadcrumb-item active" aria-current="page">Page Title</li>
  </ol></nav>
  <div class="row align-items-end mb-3"> filters (col-md-2/3/4) + buttons </div>
  <hr />
  <div class="x_panel">
    <div class="x_title"><h5 class="mb-0">Section</h5><div class="clearfix"></div></div>
    <div class="x_content" style="display: block;"> grid / table / form </div>
  </div>
</div>
```

### Filters
| Need | Control |
| :--- | :--- |
| Dropdown | `<select appSelect2 id="fltr_<x>" class="form-control" (selectionChanged)="onXChange($event)">` first option `<option value="0">All</option>`; reset `$('#fltr_x').val('0').trigger('change.select2')` |
| Date range | `appDateRange` directive, or Material `mat-date-range-input` + picker (Cancel/Apply) bound to `FormGroup({start,end})` |
| Salary advance payment | `<app-advance-pay [advance] [employees] [banks]>` (`directives/advance-pay.component.ts`): paid from pot / bank + notes, used by Salary Sheet and Daily Cash |
| Month | `<app-month-picker [(ngModel)]="month" (ngModelChange)="load()">` (`directives/month-picker.component.ts`, `yyyy-MM` string, `inputId`, `small`); never `<input type="month">` (year is hard to pick in Chrome) |
| On/off | `<mat-slide-toggle>` + `.toggle-text mb-1` caption stating the mode |
| Search / Clear | `d-flex gap-2`: `btn btn-primary` (`fa fa-search`), `btn btn-outline-secondary` (`fa fa-eraser`) — Clear resets all and re-queries |

### Buttons (FA 4)
Search `btn-primary fa-search` · Clear `btn-outline-secondary fa-eraser` · Export `btn-outline-secondary pull-right fa-file-excel-o` `[disabled]="rows.length === 0"` · Create `btn-warning fa-plus` · Save `btn-primary` · Close `btn-secondary data-dismiss="modal"` · Edit `btn-info fa-edit` · Delete `btn-danger fa-trash`.

### AG-Grid
```html
<ag-grid-angular #xGrid class="ag-theme-quartz ag-theme-acmecorp" style="height:100%;width:100%;"
  [rowData]="reportdata" [columnDefs]="colDefs" [defaultColDef]="defaultColDef"
  [enableCellTextSelection]="true" [domLayout]="domLayout" [components]="frameworkComponents"
  [pagination]="pagination" [paginationPageSize]="15"
  [paginationPageSizeSelector]="[15, 30, 50, 100]"
  [pinnedBottomRowData]="pinnedBottomRowData" [getRowStyle]="getRowStyleScheduled"
  (filterChanged)="onFilterChanged()" (gridReady)="onGridReady($event)">
</ag-grid-angular>
```
- `defaultColDef = { sortable: true, filter: true, resizable: true }`, `domLayout = 'autoHeight'`, page size 15, selector `[15,30,50,100]` on **every** paginated grid (no other page sizes).
- **Dynamic columns**: `applyDistinctFilter(this.dataTableStructure.getDatatableStructure(rows))` then `.map()` tweaks (pin key column left; `' On'` columns → date-fns `yyyy-MM-dd hh:mm:ss a`). Auto 2-decimal format when header contains price/amount/value/rate/cost/commission/fee/profit/due/vat.
- **Distinct filter**: headers listed in `directives/distinct.filter.ts` (Category, Brand, Shop, Supplier, Payment Mode, …) get the checkbox filter — add new categorical headers there.
- **Totals**: `getTotalRowData(rows)` → `pinnedBottomRowData`; recompute via `forEachNodeAfterFilter` in `onFilterChanged()`; style `#669999`.
- Sizing: `GridService.resizeGridColumns(api)` in `setTimeout` (300 ms on ready, 100 ms after load).
- Row actions: `cellRenderer: 'actionRenderer'`, `cellRendererParams: { name, action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit', onEdit: d => this.onAction('edit', d) }`, `frameworkComponents = { actionRenderer: ActionRendererComponent }`.
- Export: `api.exportDataAsCsv({ fileName })` (show `Grid Not Found` error if missing) or `IExcelService` for formatted xlsx.
- Empty result: clear `reportdata`, `colDefs`, `pinnedBottomRowData`.

### Forms & feedback
- Create/Edit forms in a Bootstrap modal `#<entity>FormModal`, `$('#xFormModal').modal('show'|'hide')`, title `{{ x.id ? 'Update X' : 'Create X' }}` (ref `pages/employees`, `suppliers`, `customers`).
- Inline settings tables (`pages/constants`): `table table-bordered table-hover align-middle` in `.table-responsive`, saved on `(change)`.
- Empty state `<div class="mb-2 text-muted">No X configured.</div>`.
- Toasts: `SnackBarService.showSuccess/showError/showWarning`. Confirm destructive: `Swal.fire({ title, text, icon:'warning', showCancelButton:true, confirmButtonText:'Delete', confirmButtonColor:'#d9534f' })`; `input:'textarea'` when a reason is required. Loading is automatic — no per-page spinners.

### Charts (Chart.js 4)
- Live: AI assistant `pages/chat` (`drawChart`) + `pages/canvas` (`<app-canvas [config]>`).
- Report pattern (`docs/reference-patterns/report-with-charts/`): Tabular/Graph toggle; `bar-compare`, `line-trend`, `pie`, `doughnut`; Top-N selector; PNG via `chart.toBase64Image()`; KPI cards. Always `destroy()` the previous chart before re-render and in `ngOnDestroy`; render in `setTimeout(…,100)` after switching to graph. `import Chart from 'chart.js/auto';`
- **Every report page (user rule):** Refresh button and connection status on the right of the breadcrumb bar; filters on top, shared by all views; below them a **Summary | Table | Graph** switch (Summary = KPI cards, only when the report has them; Table is the default) plus an **Info** button opening a modal with the formulas and notes (no help text on the page). The grid fills the window (`gridHeight` from `fitGrid()`), so the page does not scroll. Data and charts never share one screen. Keep the grid in the DOM with `[hidden]` (column filters and sort survive) and the charts under `*ngIf` (draw after switching to graph, destroy when leaving it). Clicking a chart bar should filter and open the table. Live example: `qbizo-reports` (`view`, `setView()`, `#viewBar` template).
