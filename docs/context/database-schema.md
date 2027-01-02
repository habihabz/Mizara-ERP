# Database Schema — `Mizara-ERP` (SQL Server, schema `dbo`)

> Generated from the live dev database on 2026-12-08. **Update this file whenever you add/alter a table** (regenerate with the query at the bottom).
> No foreign keys — relationships are by convention (see "Relationships"). Rules for writing SQL: [database-rules.md](database-rules.md).

Types: `nvarchar(n)`/`varchar(n)`, money `decimal(14,2)` (newer tables) or `decimal(18,2)`. `PK` = `INT IDENTITY` primary key. Every table has `<p>_cre_by int, <p>_cre_date datetime` (some also `<p>_upd_by`, `<p>_upd_date`) — omitted below as **[audit]** / **[audit+upd]**.

## Security & menus
| Table (prefix) | Columns |
| :--- | :--- |
| `Users` (u_) | u_id PK, u_name, u_username, u_password nvarchar(max), u_email, u_role_id → roles, u_is_admin Y/N, u_active_yn, [audit] |
| `roles` (r_) | r_id PK, r_name varchar(35), r_active_yn, [audit] |
| `Menus` (m_) | m_id PK, m_name, m_link (Angular route or option key), m_fa_icon, m_parrent → Menus (0 = top), m_type `Menu`/`MenuItem`/`Option`, [audit] |
| `RoleMenu` (rm_) | rm_id PK, rm_role → roles, rm_menu → Menus, [audit] |
| `MobileMenus` (mm_) | mm_id PK, mm_key varchar(50) unique (staff-app screen key: cash_bank, reorder, purchase_dash, attendance, staff_salary, shop_sales, items, new_purchase, purchases, add_expense, expenses, online_orders, qbizo_customers, stock_ageing, weekly_offers, ai_assistant, all_menus), mm_name, mm_description, mm_icon (FA4), mm_sort, mm_active_yn, [audit] |
| `MobileRoleMenu` (mrm_) | mrm_id PK, mrm_role → Roles, mrm_menu → MobileMenus, mrm_sort, mrm_home_yn (tile on the app home page; N = drawer only), [audit]; unique (role, menu) |
| `PasswordResetCodes` (prc_) | prc_id PK, prc_user_id → Users, prc_code varbinary (hash), prc_expiry, prc_attempts, prc_used_yn, prc_cre_date |

## Master data & partners
| Table (prefix) | Columns |
| :--- | :--- |
| `MasterData` (md_) | md_id PK, md_name varchar(50), md_active_yn, md_type varchar(40) (lookup list name: `Designation`, `Expense Category`, `CustomerType`…), [audit] |
| `Make` (ma_) — brands | ma_id PK, ma_name, ma_active_yn, [audit] |
| `Suppliers` (s_) ⚠ | s_id PK, s_name, s_active_yn, s_tax_type `Inclusive`/`Exclusive`, [audit] (cre_date is `date`) |
| `Customers` (c_) | c_id PK, c_name, c_active_yn, c_type → MasterData, c_country_code, c_phone, c_w_country_code, c_whatsapp, c_email, [audit] |
| `Shops` (s_) ⚠ | s_id PK, s_name, s_active_yn, s_latitude, s_longitude decimal(9,6), s_geofence_m int (default 100), s_wifi_ips nvarchar(200) (staff check-in area); settings (`create_shop_settings.sql`): s_code (unique), s_legal_name, s_owner_name, s_address, s_city, s_state, s_pincode, s_country, s_phone, s_email, s_gst_no (GSTIN, 15), s_pan_no, s_licence_no, s_licence_expiry, s_shop_est_no, s_shop_est_expiry (Shops & Establishment), defaults s_country_code ('+91'), s_nationality ('Indian'), s_currency ('INR'), s_bank_account → BankAccounts, s_collection_account → BankAccounts (daily collection account, create_money_book.sql), s_bill_footer, s_upd_by, s_upd_date, [audit] |
| `ShopDocuments` (sd_) | sd_id PK, sd_shop → Shops (cascade), sd_type (Trade Licence, GST Certificate, …), sd_number, sd_issue_date, sd_expiry_date, sd_file_path (GUID name in `<FileLocation>/shop-documents`), sd_file_name, sd_remarks, sd_cre_by, sd_cre_date, sd_upd_by, sd_upd_date |
| `CountryCodes` (cc_) | cc_id PK, cc_name, cc_code, [audit] |
| `Constants` (cn_) | cn_id PK, cn_key varchar(100) (unique key), cn_name, cn_value_type, cn_value nvarchar(500), cn_description, [audit+upd] |

⚠ `Suppliers` and `Shops` share prefix `s_` — always alias and qualify.

## HR
| Table (prefix) | Columns |
| :--- | :--- |
| `Employees` (e_) | e_id PK, e_code (auto `EMP0001`), e_name, e_designation → MasterData(`Designation`), e_shop → Shops, e_country_code, e_phone, e_home_country_code, e_home_phone, e_email, e_nationality, e_join_date date, e_salary decimal(18,2), e_pay_type `Fixed`/`Daily`/`Hourly`, e_passport_no, e_passport_expiry date, e_visa_expiry date, e_aadhaar_no varchar(12) unique, e_aadhaar_details, e_user → Users, e_remarks, e_active_yn, [audit] |
| `Attendance` (a_) | a_id PK, a_employee → Employees, a_date date (unique per employee), a_start_time time, a_end_time time, a_hours decimal(6,2) **computed**, a_remarks, a_self_yn, a_start_method (Supervisor/GPS/Wi-Fi), a_start_lat, a_start_lng, a_start_distance_m, a_start_ip, a_end_method, a_end_lat, a_end_lng, a_shop → Shops (shop worked at, NULL = home), a_corrected_yn, a_orig_start, a_orig_end, a_upd_by, a_upd_date, [audit] |
| `SalaryAdvances` (sa_) | sa_id PK, sa_employee → Employees, sa_date, sa_month date (1st of salary month), sa_amount > 0, sa_payment_mode `Cash`/`Bank`, sa_account → BankAccounts (Bank only), sa_pot → MoneyPots (cash; NULL = cash box), sa_denoms (notes paid, JSON), sa_remarks, [audit+upd] |
| `SalaryAdditions` (sad_) | sad_id PK, sad_employee → Employees, sad_type `Incentive`/`Bonus`, sad_date, sad_month date (1st of the salary month it is added to), sad_amount > 0, sad_remarks, sad_release (sr_id when made from extra money paid at release), [audit+upd]; locked once that month is released |
| `StaffPurchases` (stp_) | stp_id PK, stp_employee → Employees, stp_date, stp_month date, stp_bill_no nvarchar(30) unique when set (Qbizo bill number), stp_bill_id bigint (Qbizo TransactionID), stp_amount > 0, stp_remarks, [audit+upd] |
| `EmployeeShops` (es_) | es_id PK, es_employee → Employees (cascade), es_shop → Shops, unique (employee, shop) — other shops a staff member may work at |
| `SalaryReleases` (sr_) | sr_id PK, sr_employee → Employees, sr_month date (unique with employee), frozen sr_pay_type, sr_rate, sr_days, sr_hours, sr_gross, sr_advances, sr_purchases, sr_incentives, sr_bonus (default 0), sr_net, sr_paid_mode Cash/Bank, sr_account → BankAccounts, sr_pot → MoneyPots (cash; NULL = cash box), sr_denoms (notes paid, JSON), sr_paid_date, sr_remarks, sr_released_by, sr_released_date |

## Accounts (cash, bank, expenses, purchase money)
| Table (prefix) | Columns |
| :--- | :--- |
| `BankAccounts` (ba_) | ba_id PK, ba_name, ba_bank_name, ba_account_no, ba_ifsc, ba_branch, ba_type varchar(10), ba_opening_balance, ba_shop → Shops, ba_remarks, ba_active_yn, [audit] |
| `DailyCash` (dc_) — one row per shop+date | dc_id PK, dc_shop, dc_date, dc_status `Open`/`Closed`, dc_opening_denoms / dc_closing_denoms nvarchar(max) JSON, dc_opening_cash, dc_closing_cash, dc_erp_cash, dc_erp_bank, dc_collection_account → BankAccounts, dc_expenses, dc_bank_expenses, dc_bank_deposit, dc_deposit_account, dc_savings, dc_savings_source `Cash`/`Bank`, dc_savings_account, dc_purchase_cash, dc_purchase_bank, dc_other_cash, dc_other_bank (money book: salary, transfers, owner money), dc_opening_difference (counted at open − money book cash box, recalcCashOpening), dc_savings_denoms / dc_deposit_denoms (JSON notes moved to savings / bank at close; closing denoms = what stays), dc_bank_opening, dc_bank_closing, dc_expected_cash, dc_cash_difference, dc_expected_bank, dc_bank_difference, dc_remarks, dc_closed_by, dc_closed_date, [audit+upd] |
| `DailyCashBank` (dcb_) | dcb_id PK, dcb_daily_cash → DailyCash, dcb_account → BankAccounts, dcb_opening_balance, dcb_closing_balance |
| `Expenses` (ex_) | ex_id PK, ex_date, ex_shop, ex_category → MasterData(`Expense Category`), ex_description, ex_paid_to, ex_amount, ex_payment_mode `Cash`/`Bank`/`Purchase`, ex_account → BankAccounts, ex_reference, ex_remarks, ex_purchase_advance → PurchaseAdvances, ex_pot → MoneyPots (cash expense paid from another pot; NULL = cash box), [audit+upd] |
| `MoneyPots` (mp_) — `create_money_book.sql` | mp_id PK, mp_shop (0 = shared bank), mp_type `Cash`/`Change`/`Petty`/`Savings`/`Bank`/`Owner` (one per shop+type; Bank one per account), mp_name, mp_bank_account → BankAccounts, mp_opening_balance, mp_opening_date, mp_opening_denoms (JSON [{t,d,c}] notes counted, cash pots; opening = their total), mp_ledger (offline ERP ledger, NULL = default), mp_sort, mp_active_yn, [audit+upd] |
| `MoneyEntries` (me_) | me_id PK, me_shop, me_date, me_kind `Transfer`/`Money in`/`Money out`/`Excess`/`Shortage`/`Own money in`/`Own money spent`/`Repay owner`, me_from_pot, me_to_pot → MoneyPots, me_amount, me_denoms (JSON [{t,d,c}] notes counted; amount = their total), me_to_denoms (transfer changing notes: notes into the to pot), me_remarks, [audit+upd] |
| `WebSettings` (ws_) | ws_key PK varchar(50), ws_value, ws_label, ws_group (General/Contact/Home/About/Contact Page), ws_type text/textarea/url, ws_hint, ws_sort, ws_upd_by, ws_upd_date |
| `WebSlides` (sl_) | sl_id PK, sl_eyebrow, sl_title, sl_subtitle, sl_button_text, sl_button_link, sl_image (file name), sl_sort, sl_active_yn, [audit] |
| `WebCollections` (wc_) | wc_id PK, wc_name, wc_slug unique, wc_description, wc_icon (gem/necklace/ring/lipstick/leaf/perfume/gift/bag/star), wc_image, wc_sort, wc_active_yn, [audit] |
| `WebProducts` (wp_) | wp_id PK, wp_collection → WebCollections, wp_name, wp_description, wp_price (NULL = ask), wp_old_price, wp_badge, wp_image, wp_featured_yn, wp_sort, wp_active_yn, wp_stock (NULL = not shown), wp_colors (JSON [{name,hex,image}]), wp_qbizo_item (Qbizo ItemID: price / MRP / stock copied by setWebProductsFromQbizo, every 30 min by WebStockSyncWorker), wp_synced, wp_brand, wp_barcode (EAN for the photo lookup), wp_image_credit (credit of a photo from an open product database), [audit]; SPs setWebProductsFromQbizo, setWebProductPhoto |
| `WebEnquiries` (we_) | we_id PK, we_name, we_phone, we_email, we_subject, we_message, we_product → WebProducts, we_status New/Replied/Closed, we_notes, we_ip, we_cre_date, we_upd_by, we_upd_date |
| `Categories` (cat_) — tree | cat_id PK, cat_name, cat_slug unique, cat_parent → Categories (NULL = top), cat_description, cat_image, cat_icon, cat_sort, cat_show_online_yn, cat_seo_title, cat_seo_description, cat_active_yn, [audit+upd] |
| `Make` (ma_) = **brands** | legacy columns + ma_slug, ma_logo, ma_description, ma_show_online_yn, ma_sort |
| `Attributes` (at_) | at_id PK, at_name unique (Colour, Size, Material, Plating, Volume, Shade, Gender, Occasion), at_type `text`/`color`, at_filterable_yn (shop filter), at_sort, at_active_yn |
| `AttributeValues` (av_) | av_id PK, av_attribute → Attributes, av_value (unique per attribute), av_color #RRGGBB, av_sort, av_active_yn |
| `Products` (pr_) | pr_id PK, pr_code unique (auto PRD00001), pr_name, pr_slug unique, pr_category → Categories, pr_brand → Make, pr_unit (MasterData `Unit`), pr_short_desc, pr_description, pr_tags, pr_hsn, pr_gst_rate (prices incl. GST), pr_weight_g, pr_length_cm/width/height, pr_show_online_yn, pr_featured_yn, pr_new_arrival_yn, pr_cod_yn, pr_return_days, pr_seo_title, pr_seo_description, pr_active_yn, [audit+upd] |
| `ProductVariants` (pv_) — ≥ 1 per product | pv_id PK, pv_product, pv_sku unique (auto `<code>-n`), pv_barcode (filtered unique), pv_name ("Red / M"), pv_mrp, pv_price, pv_cost, pv_stock (= ledger sum, never edit directly), pv_low_stock, pv_weight_g, pv_is_default_yn (exactly one), pv_sort, pv_active_yn, pv_qbizo_item (Qbizo ItemID, filtered unique; price / MRP / stock follow Qbizo) |
| `ProductVariantAttributes` (pva_) | pva_variant, pva_attribute, pva_value → AttributeValues (one value per attribute per variant) |
| `ItemPhotos` (ip_) | ip_id PK, ip_item (Qbizo ItemID), ip_code, ip_name, ip_barcode (when taken), ip_file (website images folder), ip_sort (0 = main), ip_cre_by, ip_cre_date — product photos of Qbizo items (Qbizo's own ItemImages is empty and read-only); max 12 per item |
| `ProductImages` (pi_) | pi_id PK, pi_product, pi_variant (NULL = all variants), pi_file (website images folder), pi_alt, pi_sort (lowest = main), pi_credit (credit of a photo from an open product database; kept by saveProduct for the same file) |
| `ProductSpecs` (ps_) | ps_product, ps_attribute, ps_value — fixed facts used as shop filters |
| `StockLedger` (stl_) | stl_id PK, stl_variant, stl_date, stl_qty ±, stl_type (Opening/Adjustment/Damage/Stock Count/Purchase/Return/Online Order/Order Cancel/Sale), stl_ref, stl_balance, stl_remarks, stl_cre_by |
| `PurchaseAdvances` (pa_) | pa_id PK, pa_date, pa_shop, pa_person, pa_purpose, pa_supplier, pa_cash_taken, pa_bank_taken, pa_bank_account, pa_bank_reference, pa_status `Open`/`Settled`, pa_settle_date, pa_purchase_amount, pa_bill_no, pa_cash_returned, pa_bank_returned, pa_return_account, pa_pot → MoneyPots (cash taken from; NULL = cash box), pa_return_pot → MoneyPots (cash balance back to; NULL = same pot), pa_extra_pots (JSON [{p,a}] extra cash from other pots, part of pa_cash_taken), pa_take_denoms (JSON [{t,d,c}] notes taken out of the main pot), pa_return_denoms (JSON [{t,d,c}] balance notes put back at settle), pa_remarks, pa_posted_yn, pa_voucher_no, pa_posted_date, pa_posted_by, [audit+upd] |
| `PurchaseAdvanceBills` (pab_) | pab_id PK, pab_advance → PurchaseAdvances, pab_date, pab_supplier → Suppliers (nullable), pab_supplier_name, pab_bill_no, pab_bill_amount, pab_paid_amount, pab_details, pab_file_path, pab_file_name, [audit+upd] |
| `SupplierPayments` (spm_) | spm_id PK, spm_date, spm_shop → Shops, spm_supplier_id bigint (Qbizo Accounts.AccountID, nullable), spm_supplier_name, spm_amount > 0, spm_payment_mode `Cash`/`Bank`, spm_account → BankAccounts (Bank only), spm_reference, spm_remarks, spm_posted_yn, spm_voucher_no, spm_posted_date, spm_posted_by, [audit+upd] — `db/create_supplier_payments.sql` |

## Offline ERP (Qbizo)
Qbizo's own data is not in this database (it is read through `api/Qbizo`; see desktop.md).

| Table | Columns |
| :--- | :--- |
| `WhatsAppInvites` (wi_) | wi_id PK, wi_phone varchar(20) unique (digits with country code, e.g. 919562098483), wi_name, wi_source (`Qbizo`), wi_status `Invited`/`Joined`/`Declined`, wi_invite_count, wi_last_invited, [audit+upd] |

SPs: `getWhatsAppInvites`; `createOrUpdateWhatsAppInvite(@wi_phone, @wi_name, @wi_status, @wi_user)`, where `Invited` adds 1 to the count; `deleteWhatsAppInvite(@wi_phone)`. Constants: `WHATSAPP_COMMUNITY_LINK`, `WHATSAPP_INVITE_MESSAGE` (`{name}`, `{link}`).

## AI assistant & logs
| Table (prefix) | Columns |
| :--- | :--- |
| `Chats` (ct_) | ct_id PK, ct_session_id, ct_question, ct_response, ct_prompt, ct_sql (all nvarchar(max)), ct_saved_yn, ct_reported_yn, [audit] |
| `AiRules` (ar_) | ar_id PK, ar_details nvarchar(max), ar_active_yn, [audit] |
| `TableDetails` (td_) | td_id PK, td_table_name, td_column_name, td_remarks (column descriptions for the AI) |
| `TableRemarks` (tr_) | tr_id PK, tr_table_name, tr_remarks, tr_active_yn |
| `ErrorLogs` (el_) | el_id PK, el_controller, el_page, el_action, el_error, [audit] |

## Relationships (by convention, always `LEFT JOIN`)
- `*_cre_by`, `*_upd_by`, `*_closed_by`, `*_posted_by`, `e_user` → `Users.u_id`
- `*_shop` → `Shops.s_id` · `*_supplier` → `Suppliers.s_id`
- `c_type`, `e_designation`, `ex_category` → `MasterData.md_id` (filter `md_type`)
- `*_account`, `ba_*`, `dc_*_account`, `pa_*_account` → `BankAccounts.ba_id`

## Functions
| Name | Kind | Purpose |
| :--- | :--- | :--- |
| `GetGulfTime()` / `GetIndiaTime()` | scalar | The only "now": India time, UTC+5:30 (legacy name; `set_india_time.sql`) |
| `fn_hasOption(@user, @key)` | scalar | `'Y'/'N'` — role has Option permission |
| `fn_checkOptionAllocatedByValue` | inline TVF | Row-set version of the above |
| `fn_bankMovements(@account)` | inline TVF | Single source of bank-account movements (ledger) |
| `SplitString(@str)` | TVF | Returns `(Item)`; normalize tabs first |
| `CalculateVat(@AmountType, @Price, @VatRate)` | TVF | `Inclusive`/`Exclusive`/`Import` — for future POS |

## Stored procedures (by module)
- **Auth/users**: getlogin, getUsers, getUser, getUserByUsername, createOrUpdateUser, deleteUser, updateUserPassword, sendPasswordResetCode, verifyPasswordResetCode, resetPassword, sendUsernameReminder
- **Roles/menus**: getRoles, getRole, createOrUpdateRole, deleteRole, getMenus, getMenu, getMenuTypes, getMenusByType, getMenusByRoleAndType, getMenuItemByRoleAndParrent, createOrUpdateMenu, deleteMenu, createOrUpdateRoleMenu, getMobileRoleMenus(@role), saveMobileRoleMenus(@role,@json,@user) (full list), getMyMobileMenus(@username) (admins: every active screen), checkMobileMenu(@username,@keys comma list → allowed Y/N) (`create_mobile_menus.sql`), checkOptionAllocatedByValue, checkQbizoAccess (`@username` → `allowed` Y/N: active admin or role has `qbizo-reports`, `qbizo-margins`, `qbizo-forecast`, `qbizo-customers` or `qbizo-items`; now any page with `m_link LIKE 'qbizo-%'`; latest definition in `create_qbizo_cash_reorder_menu.sql`)
- **Master/partners**: get/getXs/createOrUpdate/delete for MasterData (+ getMasterDataTypes, getMasterDatasByType), Make (`getmake` lower-case), Supplier, Customer, Shop, CountryCode, Constant (+ getConstantByKey, updateConstantValue); shop settings (`create_shop_settings.sql`): getShops / getShop (+ s_bank_account_name, s_doc_count, s_doc_alerts = expired or ≤ 30 days), createOrUpdateShop (all settings when `@all = 'Y'`; GSTIN / PAN format, PAN inside GSTIN must match), deleteShop (refused while any `*_shop` column uses it), getShopDocuments(@shop,@username), createOrUpdateShopDocument, deleteShopDocument (file kept on disk), getShopDocumentFile, function fn_canSeeShopDocuments(@username)
- **HR**: getEmployees, getEmployee, createOrUpdateEmployee, deleteEmployee, getAttendances, getAttendance, createOrUpdateAttendance, deleteAttendance, getPayrollReport, getHrDashboard, getSalarySheet, getSalaryAdvances, getSalaryAdditions, createOrUpdateSalaryAddition, deleteSalaryAddition, createOrUpdateSalaryAdvance, deleteSalaryAdvance, getStaffPurchases, createOrUpdateStaffPurchase, deleteStaffPurchase, releaseSalary, unreleaseSalary, getSalarySlip, getMyStaffHome, startMyAttendance, endMyAttendance, checkInsideShop, getShopLocations, updateShopLocation; getAttendanceBoard, saveEmployeeShops, importAttendance (bulk Excel import, @json rows, @save, @overwrite, @user — in create_staff_self_service.sql); functions fn_salarySheet (TVF, live month figures), fn_salaryReleased, fn_isStaffSupervisor, fn_canManageAttendance, fn_employeeShops (TVF)
- **Mobile dashboard** (`create_mobile_dashboard.sql`): getMobileDashboard(@shop) → one row `md_*` (online-shop orders today / month, new, to ship, in transit; Daily Cash today; expenses; purchase money open / balance / unposted / bills this month; low / out-of-stock variants)
- **Remember-me sessions** (`create_refresh_tokens.sql`): table `UserRefreshTokens` (urt_: user, hash CHAR(64) unique, family GUID = one login, device, pw_stamp = SHA-256 of u_password, expires, family_expires, used_date, revoked_yn); SPs createRefreshToken(@username,@hash,@device), useRefreshToken(@hash,@new_hash) → id/message/username, revokeRefreshToken(@hash); Constants `REFRESH_TOKEN_DAYS`, `REFRESH_TOKEN_MAX_DAYS`
- **Website**: getWebSettings, saveWebSettings(@json,@user), getWebSlides/createOrUpdateWebSlide/deleteWebSlide, getWebCollections/createOrUpdateWebCollection/deleteWebCollection, getWebProducts(@collection,@active_only,@featured,@collection_slug)/createOrUpdateWebProduct/deleteWebProduct, getWebEnquiries/createWebEnquiry(@json,@ip)/updateWebEnquiry/deleteWebEnquiry (writes take one JSON object)
- **Catalog** (`create_products.sql`): getCategories(@active_only → cat_level, cat_path, counts), createOrUpdateCategory (blocks cycles), deleteCategory; getBrands/createOrUpdateBrand/deleteBrand (table Make); getAttributes, getAttributeValues(@attribute,@active_only), createOrUpdateAttribute (JSON with full `values` list), deleteAttribute; getProducts(@category incl. descendants, @brand, @status ''/Active/Inactive/LowStock/NoStock/NoPhoto, @online, @search), getProduct, getProductVariants (pv_attrs_json), getProductImages, getProductSpecs, saveProduct (one JSON: product + variants[] (attrs [av_id], opening_stock) + images[] (pi_variant_index) + specs [av_id]; lists are full-replace), deleteProduct (blocked after stock movements), adjustStock(@variant,@qty ±,@type,@remarks,@user), getStockLedger(@variant); function `fn_slugify`
- **Product photos** (`create_item_photos.sql`): getItemPhotoCounts (item, photos, shop_photos, product, main_file), getItemPhotos(@item) (1 own, 2 shop images not own), getItemPhotoFiles(@item → [Value]), addItemPhoto(@item,@code,@name,@barcode,@file,@user) (also appends to the linked shop product's ProductImages), deleteItemPhoto(@id) (message = file to remove or KEEP; removes it from the shop product), setItemPhotoMain(@id) (item + shop product order), deleteItemShopPhoto(@id = pi_id) (file or KEEP; hides the product when no photo is left); addItemPhoto also removes found-online images (pi_credit) of the product and shows a hidden product that had no photo; menu `qbizo-item-photos` under Offline ERP, MobileMenus `item_photos`
- **Shop from Qbizo** (`create_shop_qbizo_import.sql`): prepareQbizoProduct(@item,@brand,@user → brand id), linkQbizoProduct(@product,@item,@credit), getQbizoLinkedItems, shopSyncFromQbizo(@json [{item,price,mrp,stock}],@user), addFoundProductPhoto(@product,@file,@credit)
- **Online shop** (`create_shop.sql`): view `vw_ShopProducts` (products visible online + card price, stock total, photos); shopGetCategories, shopGetBrands, shopGetProducts (6 result sets: meta, items, breadcrumb, sub-categories, brand facets, attribute facets), shopGetProduct (7 sets), shopSuggest (3 sets), shopGetCart(@variants), shopGetSitemap
- **Shop customers** (`create_shop_customers.sql`): tables `ShopCustomers` (sc_: name, username, email, phone, password_hash, google_sub, token_version, failed_logins, locked_until, active_yn) and `ShopCustomerAddresses` (sca_: customer, name, phone, line1/2, landmark, city, district, state, pincode, country, type Home/Work/Other, default_yn, active_yn); SPs shopGetCustomer, shopGetCustomerForLogin(@login), shopRecordLogin(@id,@ok), shopRegisterCustomer, shopGoogleLogin(@sub,@email,@email_verified,@name,@picture), shopUpdateCustomer(@id,@json), shopSetPassword, shopGetPasswordHash, shopGetAddresses, shopSaveAddress(@customer,@json), shopDeleteAddress(@customer,@id), getShopCustomers(@search), setShopCustomerActive(@id,@active); constant `SHOP_GOOGLE_CLIENT_ID`
- **Shop orders** (`create_orders.sql`): tables `ShopOrders` (so_), `ShopOrderItems` (soi_), `ShopOrderEvents` (soe_); functions `fn_shopConst(@key)`, `fn_shopOrderRank(@status)`; SPs shopAddOrderEvent, shopRestoreOrderStock, shopPlaceOrder(@customer,@json), shopSetRazorpayOrder, shopMarkOrderPaid(@rzp,@payment,@source), shopCancelOrderCore, shopCustomerCancelOrder, shopExpirePendingOrders, shopGetOrders(@customer), shopGetOrder(@no,@customer,@phone) (3 sets), getShopOrders(@status incl. Open/In Transit/Returns/Refund Due,@from_date,@to_date,@search,@payment), getShopOrderCounts, getShopOrder(@id) (3 sets), updateShopOrderStatus, cancelShopOrder, addShopOrderNote, markShopOrderRefunded, updateShopOrderPackage, getShopOrdersToPush, getShopOrdersToTrack, setShopOrderShipment(@id,@awb,@error,@user), clearShopOrderShipment, updateShopOrderTracking
- **Accounts**: getBankAccounts, getBankAccount, createOrUpdateBankAccount, deleteBankAccount, getBankLedger, getExpenses, getExpense, createOrUpdateExpense, deleteExpense, getDailyCashList, getDailyCash, getDailyCashBanks, createOrUpdateDailyCash, deleteDailyCash, recalcDailyCash, recalcDailyCashFor, getPurchaseAdvances, getSupplierAdvancePayments, getSupplierPayments, createOrUpdateSupplierPayment, deleteSupplierPayment, markSupplierPaymentPosted, getPurchaseAdvance, getPurchaseAdvanceBills, getPurchaseAdvanceExpenses, getPurchaseAdvanceJournal, createOrUpdatePurchaseAdvance, setPurchaseAdvancePots (+ @extra), setPurchaseAdvanceDenoms, fn_purchaseTakes, getShopCollectionAccount, setShopCollectionAccount, setDailyCashMoves, recalcCashOpening, fn_cashBookBefore, getMoneyNotes, deletePurchaseAdvance, markPurchaseAdvancePosted
- **AI/logs**: getChat, getChats, getChatsBySession, createOrUpdateChat, deleteChat, savePrompt, clearSavedPrompt, reportPrompt, getMySavedChats, getMyMostUsedPrompts, getAiRules, getAiRule, createOrUpdateAiRule, deleteAiRule, getTableDetails, getTableDetail, createOrUpdateTableDetail, deleteTableDetail, insertTableDetails, getTableRemarks, getTableRemark, updateTableRemark, updateColumnRemarks, getTableInformations, getProcedures, getProcedure, getErrorLogs, getErrorLog, createOrUpdateErrorLog, deleteErrorLog

To see an SP's parameters, open its script (map in [file-map.md](file-map.md)) or run `sqlcmd -S localhost -E -d "Mizara-ERP" -Q "EXEC sp_helptext 'dbo.<name>'"` — don't read the 100 KB `create_cash_management.sql` whole; search it for the SP name.

## Regenerate this file
```sql
SELECT t.name, STRING_AGG(CAST(c.name COLLATE DATABASE_DEFAULT + ' ' + ty.name COLLATE DATABASE_DEFAULT AS nvarchar(max)), ', ') WITHIN GROUP (ORDER BY c.column_id)
FROM sys.tables t JOIN sys.columns c ON c.object_id = t.object_id JOIN sys.types ty ON ty.user_type_id = c.user_type_id
GROUP BY t.name ORDER BY t.name;
```
