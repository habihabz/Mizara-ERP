# Mizara ERP — Context Index (read this first, then ONLY the file you need)

Mizara ERP = .NET 10 API + Angular 18 SPA + Flutter app + SQL Server, for a jewellery / cosmetics / perfume store (AED, VAT 5 %, India time — shops are in India). Built: users/menus, master data, partners, HR, accounts (cash, bank, expenses, purchase money), AI assistant. Catalog (products, variants, stock ledger) built; not built yet: online shop orders, purchasing, POS.

| If the task is about… | Read |
| :--- | :--- |
| Where a module's files are | [file-map.md](file-map.md) |
| Tables, columns, SP / function names | [database-schema.md](database-schema.md) |
| Writing SQL (naming, rules, script layout, menus) | [database-rules.md](database-rules.md) |
| How a module should behave (HR, cash, bank, purchase money, roadmap) | [business-rules.md](business-rules.md) |
| Backend: layering, controller/repository templates, config, security | [architecture.md](architecture.md) |
| Angular code, page layout, grids, buttons, charts | [frontend.md](frontend.md) |
| Flutter app | [mobile.md](mobile.md) |
| Adding a CRUD screen or report (step-by-step) | [recipes.md](recipes.md) |
| Online shop shop.mizarafancy.com (storefront, store API) | [shop.md](shop.md) |

**Rules for AI sessions**
1. Read this index, then only the 1–2 files the task needs. Don't scan the repo.
2. For a new CRUD screen, copy the Employees files listed in [recipes.md](recipes.md) — don't study other modules.
3. Search big files (`create_cash_management.sql`) by name instead of reading them.
4. When you add a table, SP, controller, page or rule, update the matching file here in the same change.
