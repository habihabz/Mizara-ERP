# Database Rules & SQL Conventions

Tables/columns: [database-schema.md](database-schema.md). Business logic inside SPs: [business-rules.md](business-rules.md).

## At a glance
- **Engine**: SQL Server (dev, `Server=localhost;Database=Mizara-ERP`, Windows auth) / Azure SQL (prod), single schema `dbo`.
- The DB was restored from the TCOMP ERP backup and cleaned with `db/cleanup_after_tcomp_restore.sql` (drops laptop/Noon objects). **Never re-run it** now that new modules exist (it keeps only its keep-list). `db/create_table_detail_and_error_log_procs.sql` adds 4 SPs the original DB lacked. Pre-cleanup backup: `Mizara-ERP_before_cleanup_20261207.bak`. TODO: schema-only `db/00_base_schema.sql` for a fresh prod DB.
- Original 17 tables have **no create scripts** in the repo; newer modules each have one script in `db/`.
- **No foreign keys** — integer columns hold the related id. Always `LEFT JOIN` lookups (with the `md_type` filter for `MasterData`).
- Laptop columns dropped: `Suppliers.s_gen_serial_yn`, `Shops.s_box_allocation_yn`, `CountryCodes.cc_noon_code`, `cc_noon_fbn_fee`. Positional `EXEC` in repositories must match SP parameter order.

## Naming
| Element | Convention | Example |
| :--- | :--- | :--- |
| Tables | PascalCase plural | `Users`, `Suppliers` (planned `Products`, `SalesInvoices`, `StockLedger`) |
| Columns | `<prefix>_<snake_case>` | `cn_value`, `c_phone` |
| PK | `<prefix>_id INT IDENTITY`, constraint `PK_<Table>` | `cn_id` |
| Audit | `<p>_cre_by INT`, `<p>_cre_date DATETIME` (+ `_upd_by`, `_upd_date`), default `dbo.GetGulfTime()` | |
| Flags | `CHAR(1)` `'Y'/'N'`, named `*_yn` | `c_active_yn` |
| Money | `DECIMAL(18,2)` (accounts tables use `14,2`) | |
| Procedures | camelCase verb-first: `get*`, `createOrUpdate*`, `delete*`, `update*`, `upload*`, `recover*`, `validate*`, `toggle*` | `getConstants` |
| Functions | `fn_<camelCase>` (+ legacy `GetGulfTime`, `SplitString`) | `fn_hasOption` |
| Indexes / defaults | `IX_<Table>_<Cols>`, unique `UX_<Table>_<Col>`, `DF_<Table>_<Col>` | |

Pick a **unique prefix** for new tables (`s_` is already shared by Shops and Suppliers). Keep legacy names (`m_parrent`).

## Mandatory rules
| Rule | Detail |
| :--- | :--- |
| Current time | `dbo.GetGulfTime()` only — never `GETDATE()` (also in defaults). Despite the name it returns **India time** (UTC+5:30, from `GETUTCDATE()`); `dbo.GetIndiaTime()` is the same. Defaults block `ALTER FUNCTION`: `db/set_india_time.sql` drops and restores them. |
| Optional joins | `LEFT JOIN` / `OUTER APPLY` for lookups and optional stock rows. |
| String splitting | `dbo.SplitString(REPLACE(REPLACE(REPLACE(@str, CHAR(13), ','), CHAR(10), ','), CHAR(9), ','))`, then `LTRIM(RTRIM(Item))`. `STRING_SPLIT` is also fine. |
| Write result | One row `SELECT <id> AS id, '<message>' AS message` (`id > 0` ok, `0` fail) → `DbResult`. Validation: `SELECT 0 AS id, 'reason' AS message; RETURN;` |
| Multi-step writes | `BEGIN TRY BEGIN TRAN … COMMIT END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; SELECT 0 AS id, ERROR_MESSAGE() AS message; END CATCH` |
| Permissions | `Menus` rows with `m_type = 'Option'`, `m_link = '<Key>'`; check `dbo.fn_hasOption(@user, 'Key') = 'Y'`. Suggested keys: `RestrictCostInformation`, `DeleteRecentSale`, `DeleteOldSale`, `GiveDiscountAbove10Pct`. |
| Config values | In `dbo.Constants`, read by `cn_key` — never hard-coded. |
| Deletes of sales/returns | Snapshot rows as JSON (`FOR JSON PATH, INCLUDE_NULL_VALUES`) into a `*DeleteHistory` table with a reason (pattern: `docs/reference-patterns/master-detail-transaction/*.sql`). |
| Margin vs % | Margin (AED) = Selling − Cost − Discounts/Fees; Profit % = Profit / Selling × 100. Never mix. |
| VAT | 5 %. Decide inclusive/exclusive once; suppliers have `s_tax_type`. |

## Script conventions (`db/<snake_case>.sql`)
- One script per feature, in order: tables (guarded `IF OBJECT_ID(...) IS NULL`), seed data, procedures, **menu registration**.
- `CREATE OR ALTER PROC dbo.<name>`, `SET NOCOUNT ON;`, batches separated by `GO`.
- SP parameters mirror API names with safe defaults (`@rp_supplier INT = 0`, `@rp_date_range VARCHAR(50) = ''`).
- Date ranges arrive as `'yyyy-MM-dd,yyyy-MM-dd'`; split with `TRY_CAST(... AS DATE)`; empty = no filter.
- **Report column aliases are human-readable** (`[Invoice No]`, `[Selling Price]`, `[Created On]`) — the grid uses them as headers; columns ending ` On` are treated as date-times.
- Money: `CAST(ISNULL(x,0) AS DECIMAL(18,2))`. Flags shown as `'Yes'/'No'`.
- User display name: `TRIM(CONCAT(ISNULL(u.u_username,''), ' ', ISNULL(u.u_name,'')))`.
- Prefer `#temp` / table variables for staging, `TRY_CAST` for user input, `FOR JSON PATH` only for snapshots.
- Add an `IX_` index on every column you filter/join by.
- **Menu registration**: `INSERT dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)` guarded by `IF NOT EXISTS`, then `dbo.RoleMenu (rm_role = 1, rm_menu, …)`. `m_type`: `'Menu'` (sidebar group, `m_parrent = 0`), `'MenuItem'` (page, `m_link` = route), `'Option'` (permission key).

## Lookups (`MasterData.md_type`)
Existing: `Designation`, `Expense Category`, customer types. Suggested for the shop: `Category`, `SubCategory`, `Unit`, `PaymentMode`, `CustomerType`, `FragranceFamily`, `Metal`, `Karat`, `Gender`. Use history tables (e.g. future `PriceHistory`) instead of overwriting information.
