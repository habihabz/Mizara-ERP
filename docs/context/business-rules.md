# Business Rules

Mizara is a fancy store (jewellery, cosmetics, perfume). Currency **AED**, VAT **5 %**, timezone Gulf (UTC+4).

## Global rules
1. **Time** — `dbo.GetGulfTime()` only.
2. **Margin (AED) ≠ Profit %** — Margin = Selling − Cost − Discounts/Fees; Profit % = Profit / Selling × 100.
3. **Deletes are audited** — sales/returns are deleted with a reason and a JSON snapshot so they can be recovered.
4. **Configurable values** (cut-off dates, thresholds, loyalty rates) live in `dbo.Constants`, read by key.
5. **Permissions** — sensitive actions (see cost, big discounts, delete old sales) are `Option` menus checked with `fn_hasOption`.

## Mobile menu allocation (`db/create_mobile_menus.sql`, page `mobile-menu-allocation` under Masters)
- Which staff mobile app screens each role sees (`MobileRoleMenu`), their order (home tiles and drawer) and whether each is a home tile. Admin users (`u_is_admin`) always get every active screen. First run gave every role every screen.
- The app calls `getMyMobileMenus` after sign-in / on start and shows only those screens; bottom tabs Sales (`shop_sales`), Items (`items`), Purchase (`purchases` or `new_purchase`), Menus (`all_menus`) are hidden without them; an older server (no endpoint) = every screen.
- Server: requests with `X-Mobile-Key` (the app, incl. `/m/`) are refused with 403 `NO_MOBILE_ACCESS` when the role lacks the screen — `[MobileMenu]` on StaffSalary (`staff_salary`), Attendance (`attendance`, `staff_salary`), Expense (`expenses`, `add_expense`), PurchaseAdvance (`purchases`, `new_purchase`), Chat (`ai_assistant`); Qbizo reports cashBank → `cash_bank`, supplierReorder → `reorder`, itemSearch → `items`, itemDetail → `items`/`reorder`, bill → `staff_salary`, payments / topItems / groups → `shop_sales` (summary stays open for the home card). Web requests are not affected. Answers are cached 1 minute per user; a save clears the cache.
- A new app screen = add a row in the MERGE of `create_mobile_menus.sql`, a key in `MobileScreen.allKeys` and `_screenDefs()` (dashboard), then give it to roles.

## HR (`db/create_employees.sql`, `create_attendance.sql`, `create_payroll_report.sql`)
- **Employees**: blank code → auto `EMP0001`. `e_pay_type` `Fixed` (e_salary = monthly), `Daily` (e_salary = rate per day present) or `Hourly` (e_salary = rate per hour). `e_aadhaar_no` 12 digits, unique, stored without spaces, masked in the grid. Mobile and home phone each have a country code. Designation = MasterData `Designation`.
- **Attendance**: unique per employee + date; `a_hours` computed (minutes / 60) from `a_start_time`/`a_end_time`. Summary shows total hours and hourly payable. `getAttendances(@employee,@from_date,@to_date)`.
- **Payroll**: `getPayrollReport(@employee,@shop,@pay_type,@from_date,@to_date)` — days/hours per employee; payable = hours × rate (Hourly), days × rate (Daily) or monthly salary (Fixed).
- **HR Dashboard** (`hr-dashboard`): `getHrDashboard(@shop,@month yyyy-MM,@months)` → one row per month (oldest first): headcount (active, joined by month end; fixed/hourly), employees who worked, attendance days, hours, fixed salary, hourly pay, total salary. Page: KPI cards (vs previous month), stacked salary bar + hours line trend (Tabular/Graph, PNG), employee breakdown via getPayrollReport.
- **Staff salary** (`db/create_staff_salary.sql`, pages `salary-sheet` / `salary-advances` / `staff-purchases` = one component `staff-salary` with route data `tab`; mobile `screens/staff/`): `SalaryAdvances` (money given before pay day, Cash or Bank + account) and `StaffPurchases` (goods bought in the shop; `stp_bill_no` = printed Qbizo bill number, `stp_bill_id` = Qbizo `TransactionID`; a bill can be entered once only) are deducted from the salary of their `*_month` (first of month, default = month of the date). `getSalarySheet(@month yyyy-MM,@shop,@employee)`: gross = Fixed salary / Daily days present × rate / Hourly hours × rate (attendance days without an end time count as a day for Daily but add no hours), net = gross − advances − purchases (negative = staff owes the shop). The bill is shown with Qbizo report `bill {id | no}`. Advances are not yet posted to Daily Cash.
- **Supervisor vs staff** (`StaffSupervisor` Option under HR, granted to role 1; `dbo.fn_isStaffSupervisor(@username)` = admin or the option; server filter `[StaffSupervisor]` on `AttendanceController`, `StaffSalaryController` and release / shop-location actions, 403 `NOT_SUPERVISOR`): only supervisors enter or edit anyone's attendance, advances and staff purchases. Everyone else uses **My Attendance & Pay** (mobile screen `my_attendance`, `StaffSelfController`): sees only their own data (staff record found by `Employees.e_user` = their login) and can only start / end their own day.
- **Self check-in** (`db/create_staff_self_service.sql`): `startMyAttendance` uses Gulf server time and is allowed only inside the shop — the request's public IP is in `Shops.s_wifi_ips` (shop Wi-Fi, works on the iPhone web version) or the phone GPS is within `s_geofence_m` (default 100, 20–2000) + min(accuracy, 50) m of `s_latitude/s_longitude` (accuracy over 500 m refused). No shop location set → staff cannot start. `endMyAttendance` records the location but does not require it. Rows store `a_self_yn`, `a_start_method` (Supervisor / GPS / Wi-Fi), distance, IP. Supervisors set the area on the web **Shops** page (Location button: use this device's location, Add my IP).
- **Attendance Manager** (Option `AttendanceManager` under HR, role 1; `fn_canManageAttendance` = admin, StaffSupervisor or this option; `[StaffSupervisor(attendance: true)]` on `AttendanceController` and `StaffSelf/getAttendanceBoard`): sees and fixes everyone's attendance without salary rights. Changing a start / end time keeps the first-entered times once (`a_orig_start`, `a_orig_end`, `a_corrected_yn`, `a_upd_by`, `a_upd_date`); the check-in method stays as recorded. **Attendance board** `getAttendanceBoard(@date,@shop)` (web Attendance page top panel with Fix / Add, HR Dashboard "Today's attendance", app Attendance "days without end time" chip): every active staff member's status that day, earlier days without an end time (62 days), corrections of the last 7 days. **Bulk import from Excel** (web Attendance page "Import from Excel", for initial / back-dated data; `Attendance/importAttendance` → `importAttendance`): template sheets Attendance (Employee Code, Date, Start, End, Shop, Remarks), Staff, How to; staff by code or exact name, shop by name (empty = home shop, or the shop already recorded when replacing). Every row is checked first (New / Update / Skip / Error: unknown staff or shop, bad or future date, end not after start, same staff and day twice, released month); save is all-or-nothing and only with no errors; existing days are skipped unless "Replace days already entered" (then kept as a correction). Imported rows have `a_start_method = 'Import'`. Max 5000 rows. Web only (also desktop), not in the app.
- **Shops per staff member**: home shop `Employees.e_shop` + `EmployeeShops` ("Can also work at" on the Employees form; saved by `saveEmployeeShops` from `createOrUpdateEmployee` when `e_other_shops` is sent). Staff can start only at one of these (`fn_employeeShops`); with more than one the app asks "Which shop are you at today?" and the check-in area of that shop is used. `Attendance.a_shop` = shop worked at (NULL = home shop); lists, board and salary use it.
- **Salary release** (`SalaryReleases`): a supervisor releases a month per staff member (paid date, Cash/Bank + account, remarks) from the salary-sheet detail (web or app). It freezes the figures as a payslip (the sheet then shows the frozen values) and locks that month's attendance, advances and purchases (`fn_salaryReleased`); not allowed while a day has no end time. Undo release unlocks. The staff member sees the payslip (`getSalarySlip` — own or supervisor), last payout and this month's pay so far in the app.

## Shops (`db/create_shop_settings.sql`, page `shops`)
- The shops are in India: defaults are +91, Indian, INR (filled once for existing shops; Employees has no passport / visa fields on screen — the columns stay for old data).
- Shop settings: code, legal name, owner, address, phone, email, GSTIN (15 chars, PAN = chars 3–12; PAN filled from it), PAN, trade licence no + expiry, Shops & Establishment no + expiry, defaults (phone country code, staff nationality, currency, default bank account), bill footer.
- Defaults are used by: new employee (country codes and nationality when empty, on choosing the shop), salary release paid by Bank and expenses paid by Bank (the shop's default bank account is chosen first).
- **Legal documents** (`ShopDocuments`): type (list + free text), number, issue / expiry, PDF or image ≤ 10 MB, remarks. Only admins or roles with Option `ShopDocuments` (Masters > Shop Documents) see and manage them (`fn_canSeeShopDocuments`, checked in every SP). Status Expired / Expiring (≤ 30 days) / Valid / No expiry; the Shops grid shows files and "N to renew" (documents + licence / S&E expiry) with a banner. Web opens files as a blob (`getShopDocumentFile`); the app gets a 5-minute HMAC-signed link (`getShopDocumentLink` → anonymous `GET /files/shop-document/{id}?u&exp&sig`, permission re-checked) and opens it in the phone browser. App screen key `shop_documents` (view only, given to role 1).
- A shop used by any `*_shop` column cannot be deleted — make it inactive.

## Accounts (`db/create_cash_management.sql` — 100 KB, search by SP name)

### Bank accounts & ledger
- `getBankAccounts(@shop)`: `ba_ledger_balance` from the ledger; `ba_current_balance` = last entered `DailyCashBank` balance. `deleteBankAccount` is blocked once the account is used.
- `fn_bankMovements(@account)` is the **single source** of movements: Collection (ERP card/UPI into `dc_collection_account`), Cash deposit, Savings in/out, Expense paid from bank, Purchase money (debit) / Purchase return (credit), Balance check (= entered balance).
- `getBankLedger(@account,@from_date,@to_date)`: Opening row (`bl_row` 0) + movements with running `bl_balance` and `bl_difference` vs entered balances.

### Expenses
- `ex_payment_mode` `Cash` / `Bank` (`ex_account` required) / `Purchase` (trip expense of a purchase advance). Categories = MasterData `Expense Category`.
- `getExpenses(@shop,@category,@payment_mode,@account,@from_date,@to_date)`.
- Every write runs `dbo.recalcDailyCash` for the affected shop + day(s): cash expenses reduce expected drawer cash; bank expenses reduce expected bank / ledger balance.
- `Purchase` rows are excluded from Daily Cash and the ledger; `createOrUpdateExpense` / `deleteExpense` refuse them — edit only through the purchase advance.

### Daily cash (one row per shop + date, `Open`/`Closed`)
- `getDailyCash(@id,@shop,@date)`: id 0 → existing row for shop+date, or a new-day template prefilled from the previous closing count + `DAILY_SAVINGS_TARGET` constant.
- `createOrUpdateDailyCash`: denominations + bank balances as JSON; totals/expected/differences computed and stored by the SP; `@close_day='Y'` requires closing count and all closing balances. `deleteDailyCash` cascades bank rows.
- **Expected cash** = opening + ERP cash − cash expenses − deposit − savings from cash − purchase cash (net).
- **Expected bank** = opening + ERP bank + deposit − bank expenses − savings from bank + savings into a tracked account − purchase bank (net).
- **Difference** = actual − expected. Expenses and purchase money come from their tables, not typed into Daily Cash.

### Purchase money (`PurchaseAdvances`, `pa_status` `Open` = money still out / `Settled`)
- Cash and/or bank (`pa_bank_account`) taken on `pa_date` to buy stock.
- **Spent** = supplier bills paid (`PurchaseAdvanceBills`; supplier linked to `Suppliers` when the name matches; bill copy file) + trip expenses (`Expenses` with `ex_payment_mode='Purchase'`, `ex_purchase_advance`).
- Spent can never exceed money taken. Settling on `pa_settle_date` requires spent + `pa_cash_returned` + `pa_bank_returned` (to `pa_return_account`) = money taken.
- `createOrUpdatePurchaseAdvance`: `@settle` Y/N (N clears settlement); `@bills` / `@expenses` JSON = full list (id → update, 0 → add, missing → remove). `deletePurchaseAdvance` removes its bills and trip expenses.
- `getPurchaseAdvances(@shop,@status,@from_date,@to_date)`: open rows always listed; returns bill/expense totals, `pa_spent`, `pa_balance`. `@status` also accepts `Unposted` (settled, not posted) and `Posted`.
- Writes run `recalcDailyCashFor(@shop,@date)` for the taken and settle days. Daily Cash stores net per day in `dc_purchase_cash` / `dc_purchase_bank` (taken − returned).
- **Journal recommendation** (no GL in the ERP; vouchers are keyed into the books): `getPurchaseAdvanceJournal(@id)` — `je_view` `Consolidated` (one journal on settle date: Dr Purchase (bill amounts) + Dr expense ledgers, Cr Cash / Cr Bank (net), Cr supplier (bill − paid)) or `Detailed` (Payment → Purchase Advance, one Purchase voucher per bill, one Journal per trip-expense day, Receipt for returned balance). Ledger names from Constants `LEDGER_PURCHASE_ACCOUNT` / `LEDGER_PURCHASE_ADVANCE` / `LEDGER_CASH_ACCOUNT`, banks by `ba_name`, suppliers by bill supplier name, expenses by category. The page opens it automatically after settling.
- `markPurchaseAdvancePosted(@id,@posted,@voucher_no,@posted_date,@user)` sets `pa_posted_yn`/`pa_voucher_no`/`pa_posted_date`; **posted purchases cannot be edited or deleted** until unmarked.
- Bill copies: `POST api/PurchaseAdvance/uploadBill` (multipart `file`, PDF/JPG/PNG/WEBP ≤ 10 MB) → GUID-named file in `ConnectionStrings:FileLocation`/purchase-bills (fallback `App_Data/Attachments/purchase-bills`, git-ignored, never under wwwroot); `getBillFile` streams to authorized users only.

### Money book (`db/create_money_book.sql`, page `money-book`, mobile `money_book`, API `MoneyBookController`)
- Starts on Constant `MONEY_BOOK_START` (2027-01-01). Pots per shop (`ensureMoneyPots` creates them): Cash box, Change, Petty cash, Savings box, Owner's money, and one Bank pot per bank account. Opening balance + date per pot (Pots & opening).
- `fn_moneyMovements(@pot)`: cash box = Daily Cash cash sales − deposits − savings (cash) ± excess / shortage at day close, − cash expenses with no pot, − purchase money taken + returned, − salary advances / salary paid in cash (employee's `e_shop`), ± money entries. Savings box = savings with no bank account. Bank pots = `fn_bankMovements` (now also salary paid by bank and money entries). Any pot = expenses with `ex_pot`.
- **Owner pot balance = amount the shop owes the owner** (own money in / spent / expenses paid by the owner raise it, Repay owner lowers it). Transfers etc. cannot use the owner pot.
- Daily Cash: cash expenses with `ex_pot` no longer reduce expected cash; `dc_other_cash` / `dc_other_bank` (`fn_moneyOtherCash` / `fn_moneyOtherBank`, from the start date) add salary paid and money entries. Salary tables have triggers that recalc Daily Cash. **Re-run `create_money_book.sql` after `create_cash_management.sql`** (it replaces `fn_bankMovements`, `recalcDailyCash`, `getDailyCash`).
- Expenses: `setExpensePot(@ex_id,@pot)` after save (Paid from: cash box / change / petty / savings / my own money).
- **Month-end journal** `getMoneyBookJournal(@shop,@month)`: consolidated vouchers dated the month end — Expenses (Payment per pot; Journal when the owner paid), Salary, Contra (deposits, savings, transfers), Owner's money (Receipt / Journal Dr Purchase / Payment), Cash short & excess, Other receipts / payments; plus pot balances at month end. Ledgers: pot `mp_ledger` or Constants `LEDGER_CASH_ACCOUNT`, `LEDGER_CHANGE`, `LEDGER_PETTY_CASH`, `LEDGER_SAVINGS_BOX`, `LEDGER_OWNER_CAPITAL`, `LEDGER_SALARY`, `LEDGER_CASH_DIFFERENCE`, `LEDGER_OTHER_RECEIPTS`, `LEDGER_OTHER_PAYMENTS`, `LEDGER_PURCHASE_ACCOUNT`; expense ledgers = category names. Purchase money keeps its own journal.

## Catalog (product master — one master for shop, website and future POS)
- Menu **Catalog**: Products, Categories, Brands (table `Make`), Attributes. Script `db/create_products.sql`.
- **Categories** are a tree (`cat_parent`); the online shop drills down through it. A category cannot move under itself or its own children; delete is blocked while it has sub-categories or products.
- **Attributes** (Colour, Size, Shade, Volume, Material…) are used two ways: a product's **variants** differ by one or more attributes (one value each), and the remaining attributes are **specs** (shop filters when `at_filterable_yn = 'Y'`). Removing a value that products use hides it instead of deleting it.
- **Every product has ≥ 1 variant**; price, MRP (shown struck through when above price), cost, SKU (auto `<code>-n`), barcode, stock and low-stock level live on the variant. Exactly one variant is the default. Prices include GST (`pr_gst_rate`; India: jewellery 3 %).
- **Stock** changes only through `StockLedger`: opening stock when a variant is first saved, then `adjustStock` (Adjustment ±, Damage −, Stock Count = counted − current, Purchase +, Return +; a reason is required, stock cannot go below zero). Later: online orders / POS post their own ledger rows.
- Removing a variant that has stock movements hides it; a product with movements cannot be deleted — set Inactive.
- Photos reuse the website image upload (`/api/Website/uploadWebImage`, served by `/api/Public/image/<file>`); the first photo is the main one; a photo can belong to one variant (colour).

## Roadmap — modules to build next
| Module | Suggested tables | Notes |
| :--- | :--- | :--- |
| ~~Products~~ | **Built** — see "Catalog" below | |
| Online shop (shop.mizarafancy.com) — storefront, accounts, checkout, orders, Delhivery built (shop.md); next: | WhatsApp messages | Razorpay + COD, Delhivery shipping, WhatsApp Cloud API messages; later phone OTP and passkeys sign-in |
| Purchasing | `PurchaseOrders` / `PurchaseOrderDetails`, goods receipt | Quantity-based; optional batch & expiry for cosmetics |
| Sales / POS | `SalesInvoices` / `SalesInvoiceDetails`, payments, discounts | Barcode scan, receipt print (QuestPDF referenced), delete-with-reason + recover |
| Returns | `SalesReturns` / `SalesReturnDetails`, purchase returns | |
| Stock | `StockLedger` (every movement) + current stock per product/shop | Transfers, stock take, low-stock alert |
| Reports | SPs only | Daily sales, by brand/category, profit, stock value, slow movers, expiry; dashboard + mobile KPIs |

When shop tables exist, update the AI prompt `business_context` in `ChatController` and fill `AiRules` / `TableDetails`.
