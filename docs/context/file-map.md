# File Map — where each domain lives

Paths: controllers `Mizara-Erp.Server/Controllers/`, interfaces `Mizara-Erp.Server/Services/`, repositories `Mizara-Erp.Server/Repository/`, models `Mizara-Erp.Server/Models/`, pages `mizara-erp.client/src/app/pages/`, Angular services `mizara-erp.client/src/app/services/`, scripts `db/`.
Naming is predictable: `XController.cs` → `IX.cs` → `XRepository.cs` → `Models/X.cs` → `services/ix.service.ts` → `models/x.model.ts`.

| Domain | Controller | Service / Repository | Page folder (route) | SQL script |
| :--- | :--- | :--- | :--- | :--- |
| Users, Roles, Menus, Login | `UserController`, `RoleController`, `MenuController`, `LoginController` | `IUser`, `IRole`, `IMenu`, `IRoleMenu`, `ILogin`, `IJwtAuthManager`, `IMail` | `users/` (users), `role/` (roles), `menu/` (menus), `menu.allocation/` (menuallocation), `login/`, `forgot-password/`, `forgot-username/` | `FORGOT_PASSWORD_RESET.sql`, `create_refresh_tokens.sql` (others in DB only) |
| Mobile Menu Allocation (staff-app screens per role) | `MobileMenuController`; filter `Middleware/MobileMenuAttribute.cs` (`[MobileMenu("key", ...)]`, `MobileMenuGuard`) on StaffSalary, Attendance, Expense, PurchaseAdvance, Chat; QbizoController maps reports → screens | `IMobileMenu` / `MobileMenuRepository` | `mobile-menu-allocation/` | `create_mobile_menus.sql` |
| Master Data & Brands | `MasterDataController`, `MakeController` | `IMasterData`, `IMake` | `master-data/`, `make/` | DB only |
| Partners & Locations | `SupplierController`, `CustomerController`, `ShopController`, `CountryCodeController` | `ISupplier`, `ICustomer`, `IShop`, `ICountryCode` | `suppliers/`, `customers/`, `shop/` (shops), `country.codes/` (country-codes) | DB only |
| HR – Employees | `EmployeeController` | `IEmployee` / `EmployeeRepository` | `employees/` | `create_employees.sql` |
| HR – Attendance | `AttendanceController` | `IAttendance` / `AttendanceRepository` | `attendance/` | `create_attendance.sql` |
| HR – Payroll Report | `PayrollReportController` | `IPayrollReport` / `PayrollReportRepository` | `payroll-report/` | `create_payroll_report.sql` |
| HR – Dashboard | `ReportController.getHrDashboard` | `IReport` / `ReportRepository` | `hr-dashboard/` | `create_hr_dashboard.sql` |
| HR – Staff salary (salary sheet, advances, staff purchases) — mobile `screens/staff/` (attendance, salary, forms, bill) | `StaffSalaryController` (+ `QbizoController` report `bill`) | `IStaffSalary` / `StaffSalaryRepository` | `staff-salary/` (routes `salary-sheet`, `salary-advances`, `staff-purchases`) | `create_staff_salary.sql` |
| Website (content, products, enquiries) | `WebsiteController`, `PublicController` (anonymous `/api/Public/`) | `IWebsite` / `WebsiteRepository` | `website-content/` (+ `web-image-picker`), `website-products/`, `website-enquiries/` | `create_website.sql` |
| Catalog (products, categories, brands, attributes, stock) | `CatalogController` | `ICatalog` / `CatalogRepository` (reads → `List<Dictionary>`, writes pass raw JSON) | `products/`, `categories/`, `brands/`, `attributes/` (photos reuse `web-image-picker` / `uploadWebImage`) | `create_products.sql` |
| Online shop (storefront) | `StoreController` (anonymous `/api/Store/`) | `IStore` / `StoreRepository` | `mizara-shop/` (static site, see shop.md) | `create_shop.sql` |
| Shop customer accounts | `StoreAccountController` (anonymous `/api/Store/account/`), `ShopCustomerController` (ERP) | `IStoreAccount` / `StoreAccountRepository`, `CustomerAuth` (cookie token) | `mizara-shop/account.html`; ERP `shop-customers/` | `create_shop_customers.sql` |
| Offline ERP (Qbizo) reports + desktop start chooser | `QbizoController` (server, over WireGuard); fallback desktop `mizara-erp.desktop/src/qbizo.js`, IPC in `main.js`, `preload.js` | `IQbizo`, `QbizoRepository` (named read-only reports, mirror of `qbizo.js`), `Models/Qbizo.cs` | ERP `start/`, `qbizo-reports/` (also routes `qbizo-margins`, `qbizo-forecast`), `services/qbizo.service.ts`, top-bar Apps link | `create_qbizo_menu.sql` |
| Qbizo customers + WhatsApp community invites | `QbizoController` (report `customers`), `WhatsAppInviteController` | `IWhatsAppInvite`, `WhatsAppInviteRepository`, `Models/WhatsAppInvite.cs` | `qbizo-customers/`, `services/whatsapp-invite.service.ts` | `create_whatsapp_invites.sql` |
| Qbizo items & stock (search, item detail, suppliers compared + suggested supplier) — web / desktop page `qbizo-items`; same reports as the mobile Items tab | `QbizoController` (reports `itemSearch`, `itemDetail`) | `IQbizo`, `QbizoRepository` (+ desktop `src/qbizo.js`) | `qbizo-items/` (`supplierAdvice()` exported) | `create_qbizo_items_menu.sql` |
| Qbizo cash & bank + reorder by supplier — web / desktop pages `qbizo-cash-bank`, `qbizo-reorder`; mobile `screens/money/`, `screens/reorder/` | `QbizoController` (reports `cashBank`, `supplierReorder`), `BankAccountController` | `IQbizo`, `QbizoRepository` (+ desktop `src/qbizo.js`) | `qbizo-cash-bank/`, `qbizo-reorder/` (`groupReorder()`, `reorderQty()`) | `create_qbizo_cash_reorder_menu.sql` |
| Shop orders + Delhivery + Razorpay | `StoreOrderController` (anonymous `/api/Store/order/`), `ShopOrderController` (ERP) | `IShopOrder` / `ShopOrderRepository`, `ShopOrderFlow` + `ShopOrderWorker`, `DelhiveryClient`, `RazorpayClient` | `mizara-shop/checkout.html`, `track.html`, account orders; ERP `shop-orders/` + top-bar badge | `create_orders.sql` |
| Accounts – Bank accounts & ledger | `BankAccountController` (`getBankLedger`) | `IBankAccount` / `BankAccountRepository` | `bank-accounts/`, `bank-ledger/` (`?account=<id>`) | `create_cash_management.sql` (`fn_bankMovements`) |
| Accounts – Daily Cash | `DailyCashController` | `IDailyCash` / `DailyCashRepository` | `daily-cash/` | `create_cash_management.sql` (`recalcDailyCash`) |
| Accounts – Expenses | `ExpenseController` | `IExpense` / `ExpenseRepository` | `expenses/` | `create_cash_management.sql` |
| Accounts – Purchase Money | `PurchaseAdvanceController` (+ `uploadBill`, `getBillFile`) | `IPurchaseAdvance` / `PurchaseAdvanceRepository` | `purchase-money/` | `create_cash_management.sql` (`recalcDailyCashFor`, journal) |
| Constants (config) | `ConstantController` | `IAppConstant` / `AppConstantRepository` | `constants/` | `create_constants.sql` |
| Reports (empty shell) | `ReportController` | `IReport` / `ReportRepository` | — (`ireport.service.ts`) | — |
| AI Assistant & Charts | `ChatController` (`business_context` prompt), `AiRuleController`, `TableDetailController` | `IChat`, `IAIService` / `AIRepository`, `IAiRule`, `ITableDetail` | `dashboard/` → `chat/` + `canvas/`, `ai-rules/`, `ai.table.info/` (table-details) | `create_table_detail_and_error_log_procs.sql` |
| Error Logging | `ErrorLogController` | `IErrorLog` | `error.log/` (error-logs) | `create_table_detail_and_error_log_procs.sql` |
| Shell | — | — | `layout/` (header, sidebar, topnav, footer), `dashboard/`, `home/`, `loading-spinner/`, `server.error/` | — |
| Mobile — staff app (dashboard, sales, purchase entry, expenses) | `LoginController`, `MenuController`, `ChatController`, `ReportController.getMobileDashboard`, `QbizoController.getReport`, `PurchaseAdvanceController`, `ExpenseController` | `IReport` / `ReportRepository`, `IQbizo` / `QbizoRepository` | `mizara-erp.mobile.app/lib/screens/*` (see mobile.md) | `create_mobile_dashboard.sql` |
| Mobile — customer shop app | `StoreController`, `StoreAccountController`, `StoreOrderController`, `PublicController` (no new APIs) | — | `mizara-shop.mobile.app/lib/screens/*` (see mobile.md) | — |
| Desktop (Windows) | — (uses the web app's APIs) | — | `mizara-erp.desktop/src/` (main.js, preload.js, offline.html) → see desktop.md | — |

**Shared wiring files** (touch for every new page/API): `Mizara-Erp.Server/Program.cs` (DI), `Mizara-Erp.Server/Models/DBContext.cs` (DbSet), `mizara-erp.client/src/app/app.module.ts`, `mizara-erp.client/src/app/app-routing.module.ts`.

**Big files — search, don't read whole**: `db/create_cash_management.sql` (100 KB), `docs/reference-patterns/master-detail-transaction/sales-order.component.ts` (57 KB).
