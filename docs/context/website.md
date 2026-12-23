# Public shop website (`mizara-website`)

Multi-page website for the shop at **https://mizarafancy.com**, with **all content managed from the ERP** (Website menu). Plain HTML/CSS/JS, no build step, brand green `#07533D` / gold `#CFA86E` (`images/logo.png`, `logo-light.png` for dark backgrounds, `mark-light.png` hero "M", `icon.png` / `favicon.ico`).

## Pages
| Page | Shows |
| :--- | :--- |
| `index.html` (Home) | Hero slider (WebSlides; old `collections.html` button links go to the online shop), promise strip, about snippet, **Our Categories** (`#categories`: WebCollections tiles linking to the online shop + "Visit our store" (directions) / "Shop online"), why-us, visit (hours + map), contact band. No product listing: buying is in the store or at shop.mizarafancy.com |
| `about.html` | Story (`about_text`), stats (years since `since_year`, collection / item counts), promise cards (`about_promise`), why-us |
| `collections.html` | **Removed (Dec 2026)**: now only redirects to `/#categories` (old links / search results). Website Products (below) are no longer shown on the site; the code (`pageCollections`, `productCard`) is kept. Was: all collections + all products; `?c=<slug>` = one collection (chips to switch). Product cards: badge, price / old price / % off / "Ask for price", stock (In stock / Only N left / Out of stock, from `wp_stock`), colour swatches (`wp_colors`; a colour photo swaps the card photo and the colour goes into the WhatsApp message), WhatsApp + Enquire buttons |
| `contact.html` | Call / WhatsApp / Email / Visit cards, enquiry form (→ WebEnquiries), hours, map, directions. `?product=<id>&name=` prefills the subject |

## Code
| File | Role |
| :--- | :--- |
| `js/site.js` | Loads `/api/Public/getSite` (sessionStorage cache 60 s), draws header/footer/WhatsApp button/announcement bar on every page, then the page by `<body data-page>`. **Every API value is escaped (`esc`) and links pass `safeUrl`** — keep it that way |
| `css/style.css` | `:root` colours, sections, products, contact form; breakpoints 1024 / 860 / 560 px. The last block ("Phones", ≤ 560 px) keeps phones compact: 2-column collection and product tiles, 2 × 2 promise / why tiles, no about logo box, shorter hero with bottom text, small map |
| `*.html` | Static fallback text (SEO / API down); `[data-s="<setting key>"]` elements are filled from settings. css/js links carry `?v=__V__` (replaced at publish) |

Settings text conventions (ERP > Website Content): `hours`, `why_points`, `about_promise` = one line per row, `Title | Text`; `about_text` paragraphs separated by a blank line.

## API (ERP backend)
- Admin (JWT): `WebsiteController` → `IWebsite` / `WebsiteRepository`; pages `website-content` (settings, slides, collections tabs), `website-products`, `website-enquiries`; shared `app-web-image-picker`.
- Products can be linked to a Qbizo item (search in the product dialog, Qbizo `itemSearch`): selling price, MRP (as old price when higher) and stock are copied by `syncWebProductsFromQbizo` (button **Update from Qbizo**) and every 30 minutes by `WebStockSyncWorker` (Qbizo `itemDetail` per item → `setWebProductsFromQbizo`). Colours are typed in the ERP (Qbizo batch colours are empty).
- **Add from Qbizo** (Website Products): Qbizo report `webCatalog` (items in stock with brand, numeric EAN, price, MRP, stock; mirrored in desktop `qbizo.js`) → pick items + website collection → `importWebProductsFromQbizo` creates linked products (name cleaned: MRP tags dropped, title case; a Qbizo item can be on the site only once). Branded items with a barcode get their **real photo** from Open Beauty / Food / Products Facts (`Services/ProductPhotoFinder.cs`, no key, only images from those hosts, ≤ 5 MB, content-checked) → `setWebProductPhoto`; **Find real photo by barcode** does the same for one product (`findWebProductPhoto`). Those photos are CC BY-SA: `wp_image_credit` is shown on the card (cleared when you upload your own photo). Coverage of Indian cosmetics there is low: upload real photos for the rest.
- Public (anonymous): `PublicController` at `/api/Public/` — `GET getSite`, `GET getProducts?collection=<slug>`, `GET image/<file>`, `POST sendEnquiry` (rate limit 5 / 10 min / IP, honeypot field `website`, max 20 / day / IP in SQL). This path is exempt from the origin / mobile-key gate in `Program.cs`, so **never add private data here**.
- Images: `<FileLocation>/website/` (server `/var/mizara/attachments/website`), JPG/PNG/WEBP ≤ 5 MB, content-checked.
- SQL: `db/create_website.sql` (run with `sqlcmd -f 65001`).

## SEO
- Static per page: `<title>`, description, canonical, Open Graph / Twitter tags, `robots` (fallback for crawlers without JS and for WhatsApp/Facebook previews).
- `site.js` `seoPage()` / `seoProducts()` then set title (`seo_title`, `seo_city`), description, canonical, `og:*`, and JSON-LD: `Store` (address, phone, socials, map), `BreadcrumbList` (inner pages), `ItemList` of `Product` + `Offer` (`currency_code`) for featured / collection products. One `<h1>` per page (later slides use `h2.slide-title`).
- `robots.txt` allows everything (Google must fetch `/api/Public/` to render content and photos); `/sitemap.xml` is proxied to `PublicController.sitemap` (pages + active collections, base = `site_url`).
- ERP `index.html` has `noindex, nofollow` — staff system stays out of search results.
- Settings group **SEO** in ERP > Website Content: `seo_title`, `meta_description`, `seo_city`, `site_url`, `currency_code`, `currency_symbol` (prices show the symbol).

## Publish
`.\deploy\publish-website.ps1 -Server root@200.97.161.59` uploads to `/var/www/mizara-website`, stamps `?v=` and installs `snippets/mizara-website-api.conf` (`deploy/nginx-website-api.conf`: `/api/Public/` → `127.0.0.1:5010`, html no-cache), adding the include to the certbot-managed site file if missing.
Content changes need **no publish** — only code/design changes do. `-ComingSoon` publishes the logo-only holding page instead; `-Https` (first time) gets the certificate.
Separate from the ERP (`erp.mizarafancy.com`) and from EduApp (Nginx `default` / `eduapp` sites), which it never touches.
