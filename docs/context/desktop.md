# Desktop app (`mizara-erp.desktop`)

Windows desktop app for Mizara ERP, built with **Electron 45** + **electron-builder** (NSIS installer).

## How it works: one codebase for web and desktop
The desktop app has **no copy of the screens**. It is a secure window that opens the deployed Angular app (`https://erp.mizarafancy.com`).
So **every change is made once, in `mizara-erp.client` (and the API)**:

| Change | Where | Reaches desktop users |
| :--- | :--- | :--- |
| Screens, menus, reports, business logic, styling | `mizara-erp.client` / `Mizara-Erp.Server` / `db` | Automatically after `deploy/publish.ps1`. No reinstall |
| Desktop-only behaviour (window, menu, offline page, icon, installer) | `mizara-erp.desktop` | After building and installing a new installer |

**One exception — Offline ERP (Qbizo) bridge.** The shop billing software (Qbizo, SQL Server on the shop network, e.g. `192.168.30.23`, database `MIZARA`) is read in one of two ways. **(1) Server, preferred:** the VPS reaches it over the WireGuard tunnel to the shop, and `QbizoController` serves the same named reports to the web and desktop pages (on when `ConnectionStrings__QbizoConnectionStr` is set). **(2) Desktop fallback:** the desktop app reads it locally on the shop network and hands rows to the Angular page `qbizo-reports` (see "Offline ERP (Qbizo)" below). `QbizoService` tries the server first. Only the data access lives in the desktop app; the screen is still in `mizara-erp.client`.

**Server (WireGuard) rules:**
- Keep `QbizoRepository.cs` and `qbizo.js` in step: same report names, params and SQL.
- On the VPS, set `AllowedIPs = 192.168.30.23/32` (not the whole LAN). On the shop side, allow only the VPS tunnel IP to TCP 1433, and never port-forward 1433.
- Use a read-only login (`db_datareader` on `MIZARA`) with `Encrypt=True;TrustServerCertificate=True;ApplicationIntent=ReadOnly`.
- Access to the API is checked with `dbo.checkQbizoAccess`: the user must be an active admin or have a role with an Offline ERP page (`qbizo-reports`, `qbizo-margins`, `qbizo-forecast`, `qbizo-ageing`, `qbizo-sales-mix`, `qbizo-offers`, `qbizo-customers`, `qbizo-items`). Web / desktop pages **Cash & Bank** (`qbizo-cash-bank`) and **Reorder by Supplier** (`qbizo-reorder`: filters, one panel per supplier, copy order / WhatsApp, row → `qbizo-items?q=<code>`). Web / desktop page **Items & Stock** (`qbizo-items`): search box (USB barcode scanner + Enter opens an exact match), results grid, item detail with suppliers compared + suggested supplier, purchase history, prices, batches, codes, sales, movements.
- Results are cached for 2 minutes.
- Qbizo runs SQL Server 2012 SP2 Express, which only supports TLS 1.0. On the VPS, `mizara-erp.service` therefore loads `/etc/ssl/mizara-qbizo.cnf` (not in `/etc/mizara`, which only root can read) (MinProtocol TLSv1, SECLEVEL=0) through the drop-in `/etc/systemd/system/mizara-erp.service.d/qbizo-tls.conf`. Remove both once Qbizo is on SQL Server 2012 SP4 or newer (TLS 1.2).

**Rule for AI sessions:** never re-implement a page or feature inside `mizara-erp.desktop`. If a page must behave differently on desktop, branch in Angular on `window.mizaraDesktop?.isDesktop` (exposed by `src/preload.js`). The desktop user agent also ends with `MizaraDesktop/<version>`.

## Files
| File | Purpose |
| :--- | :--- |
| `src/main.js` | Window (remembers size and position), single instance, app menu (Home, Print Ctrl+P, Reload F5, zoom, DevTools), offline fallback, links to other sites open in the browser, permission whitelist |
| `src/preload.js` | Exposes read-only `window.mizaraDesktop = { isDesktop, platform, qbizo: { status, report(name, params), openSettings, onChange } }` (context isolation and sandbox are on) |
| `src/qbizo.js` | Qbizo connection (`mssql`), encrypted settings, and the fixed list of named read-only reports |
| `src/qbizo-settings.html` + `qbizo-settings-preload.js` | Local "Offline ERP (Qbizo) connection" window (File menu or the Start page) |
| `src/offline.html` | Shown when the server can't be reached; Retry button, and retries by itself when the network returns |
| `build/icon.png` | 512×512 app icon (green "M" + gold swoosh from the Mizara logo, on ivory) |
| `src/logo-light.png` | White-and-gold logo shown on the offline page |
| `package.json` | Version, scripts, electron-builder config (`appId com.mizarafancy.erp`, output `dist/`) |

## Offline ERP (Qbizo)
- After login the desktop app opens **`start`** (chooser: Online ERP, Offline ERP · Qbizo, Website, Online shop); the browser goes straight to `dashboard`. On desktop only, the top bar shows an **Apps** link back to `start`.
- **`qbizo-reports`** (menu Offline ERP > Qbizo Sales Reports, `db/create_qbizo_menu.sql`): KPIs vs the previous period, daily sales (chart + grid, click a day → bills → bill items), monthly trend 6/12/24 months, busy hours, weekdays, payment methods, categories, best sellers; PNG and Excel export. Uses `QbizoService` (`services/qbizo.service.ts`).
- Reports (same names in `src/qbizo.js` and `QbizoRepository.cs`): `summary`, `recentBills` (from / to = the page period, or from older callers days 1–7 default 2; limit 5–200 default 10: newest bills first with `gp_pct` = profit / line sales + set 2 count / total / profit / gp_pct / since / until; web Qbizo Reports dashboard "Recent bills" and app Sales tab follow the chosen period, 10 at a time with Show more; desktop 1.1.1), `itemSearch` (q: words matched in code / name / descriptions / alias / part no / HSN / group / category / barcodes; params `@w1..@w4`, `@exact`, `@prefix`, LIKE ESCAPE backslash), `cashBank` (no params: 1 cash / bank books from Qbizo accounting — `Accounts` in groups Cash In Hand / Bank, `JournalDetails` + `JournalHeader` with IsActive = 1 and not deleted (edited vouchers leave an inactive copy), balance, opening today, today / month in and out; 2 last 14 days; 3 latest 25 non-sales entries with the other ledger), `supplierReorder` (days 7–180 default 30, within 0–90 default 15, cover 7–120 default 30: stock without the Damage warehouse; out of stock / running out within  days / below re-order level; cheapest supplier = lowest `BaseUnitCost` on each supplier's latest bill; suggested qty = ceil(avg daily × cover − stock)), `itemDetail` (id: 9 sets — item, warehouses, batches, prices, barcodes, monthly sales, movements, suppliers compared (per supplier: latest / min / max / avg cost per base unit = `ISNULL(NULLIF(BaseUnitCost, 0), BaseUnitPrice)` of purchase StockMovement rows, `price_rank` by latest rate then most recent, `suggested`, `latest`, `above_best`), latest 30 purchase lines; staff mobile app Items tab), `daily`, `monthly`, `pattern`, `topItems`, `groups`, `payments`, `salesMix` (from / to + split total / day / week / month → @days 0–3, day split max ~120 days: rows period (yyyy-MM-dd, Monday of the week, or yyyy-MM), category, item_group, brand (`ItemBatches.BrandID` → `GeneralMaster.Name`, MasterType 2; "GENERAL" = no brand), qty, sales (line NetTotal), profit, bills; returns not taken off. Own page `qbizo-sales-mix` "Sales by Category, Group & Brand": by category / group / brand, periods as column groups with Sales + GP %, previous period (sales, change, GP %, GP change pts), category + brand filters; app screen from the Sales tab; desktop 1.1.3), `margins` (own page `qbizo-margins` "Item Margins & Stock": same component with route data `{ tab: 'margins' }`, which hides the other tabs; KPIs + filters on top, then Table / Graph tabs: GP % items and stock-at-cost charts, a bar click lists that band in the table), `ageing` (also feeds the page `qbizo-offers` "Weekly Offer Picker" and app screen `weekly_offers`, worked out on the page: offer price = selling × (1 − offer %), an item can take it when offer price − purchase price ≥ keep % of the offer price (0 = down to cost, never below); max off in 5% steps = 1 − cost ÷ (selling × (1 − keep)); only items in stock with both prices and avg age ≥ the age chosen; "leave for a bigger offer" (default offer + 20, none above 80; 0 = off): items whose max off reaches that level are not eligible this week but listed as "Kept for X%+", so 30% shows items that suit 30% but not 50%; score = age 35 (180 d) + slow selling 25 (no sale in 30 d or stock lasting 180 d) + stock at cost ÷ biggest in the category (or group) 20 + margin close to the offer 20 (1 − (max off − offer) ÷ 30%); best N per category (default, N = 10) or per item group ("Pick from each: Group", N = 3) = picks; "smaller offer only" = not eligible but max off ≥ 5%; copy list; mobile key mapping ageing → stock_ageing, weekly_offers) (own page `qbizo-ageing` "Stock Ageing" + app screen `stock_ageing`: FIFO on `StockMovement` stock-in rows `TransactionType` 1/3 `BaseQuantity`, opening stock aged from item creation, ages as on today; optional `from` / `to` = the day the pieces came in (no 2-year limit; the page preset "All stock" sends none) and `minAge` / `maxAge` ageing days 0–36500 (`@days` / `@maxdays`); `stock` / `stock_cost` / bands = only the matching pieces, `stock_all` = whole stock, `max_age` = oldest piece; category filter on the page; desktop 1.1.2), `forecast` (own page `qbizo-forecast` "Purchase Forecast", param `days` 7–180: avg daily sales less returns over the period or since first sale, days left = stock ÷ avg, last purchase supplier/price; the page works out status and suggested qty = avg × cover days − stock), `customers` (page `qbizo-customers`), `bills`, `billItems`, `bill` (id or no: 1 header, 2 lines — staff purchases open the till bill by its number). The page sends only a report **name** and typed params (ISO dates, numbers); the SQL is fixed in `qbizo.js` and runs at READ UNCOMMITTED so it never blocks billing. IPC `qbizo:report` only answers frames from the ERP origin.
- Qbizo data rules: a bill is `SalesHeader IsActive = 1 AND IsDeleted = 0` (edited bills keep an inactive old copy with the same VoucherNumber); quantity comes from `SalesDetails.Quantity` (header `SumQuantity` is 0); profit from `SalesDetails.Profit`; returns from `SalesReturnHeader`; payments `PaymentDetails → PaymentMethods` (`TypeID 1` = cash, others bank/UPI/card); groups `ItemMaster.ProductGrouptID → ProductGroup → ProductCategory`. Qbizo stores India local time. Items: stock = `WarehouseStocks` joined to live `ItemBatches` (warehouses Primary and Damage; the item reports show Damage apart); `StockMovement` VoucherType 1 sale, 2 purchase, 3 sales return (VoucherName), `BaseQuantity` in base units, TransactionType 1 / 3 in, 2 out; prices `ItemPrices` per batch, unit and price list (Standard), base unit `ItemMaster.BaseUnitID`; barcodes `ItemBarcodes` + batch `EANBarcode` / `SystemBarcode`.
- Settings: `%APPDATA%\mizara-erp-desktop\qbizo.json` (server, port, database, user; password encrypted with Windows DPAPI via `safeStorage`). The web page never sees the password. Saving tests the connection first; a database name ending in `_TEST` is refused — use **MIZARA** only, never `MIZARA_TEST`.
- Use a **read-only SQL login** (db_datareader on MIZARA), not a sysadmin login.
- To add a report: add it to `Reports` in `Mizara-Erp.Server/Repository/QbizoRepository.cs` (server) **and** `REPORTS` in `qbizo.js` (desktop fallback; release a new installer), then call `QbizoService.report(name, params)`.

## Server address
Default `https://erp.mizarafancy.com`. Override in this order: `--url=...` argument, `MIZARA_URL` env var, `%APPDATA%\mizara-erp-desktop\config.json` (`{ "url": "https://..." }`).
The API needs no change: requests come from the `erp.mizarafancy.com` origin, which is already in `AllowedWebOrigins`.

## Commands (run in `mizara-erp.desktop`)
```bash
npm install                 # first time only
npm start                   # run against production
npm run start:local         # run against the Angular dev server (https://localhost:4200, self-signed cert trusted for localhost only)
npm run dist                # build dist/Mizara ERP Setup <version>.exe
```
Check a build without opening a window: `set MIZARA_SMOKE=1` then run the app; it prints `SMOKE url=... title=... bridge=...` and quits.

## Releasing a new installer (desktop-only changes)
1. Bump `"version"` in `package.json`.
2. `npm run dist` (builds `dist/Mizara ERP Setup <version>.exe`).
3. `deploy/publish-desktop.ps1 -Server root@<ip>` uploads it to the download page **`https://erp.mizarafancy.com/app/`** as `mizara-erp-desktop-<version>.exe` + `mizara-erp-desktop.json` {version, url, size_mb, date} (last 2 installers kept); on a computer the page shows a **Windows** card with the download and install steps. Installing over the old version keeps their settings. The desktop app does not check for updates itself.

The installer is **not code-signed**, so Windows SmartScreen shows "Windows protected your PC" → **More info → Run anyway**. Buy a code-signing certificate to remove this.
