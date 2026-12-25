# Online shop (`mizara-shop`) — https://shop.mizarafancy.com

Customer-facing e-commerce site. Plain HTML/CSS/JS (no build step), same brand as the website (wine `#5A1A2B` / deep `#360E1A`, gold `#CFA86E`; dark wine header with `images/logo-light.png`, Cormorant Garamond + Jost). **Everything it sells comes from the ERP Catalog** (Products / Categories / Brands / Attributes, see business-rules.md "Catalog"); shop details and hero slides come from ERP > Website Content.

## Status
| Phase | State |
| :--- | :--- |
| 1 Product master in ERP | Done (`create_products.sql`, Catalog menu) |
| 2 Storefront: home, category drill-down + filters, search suggestions, product page, cart, wishlist | Done |
| 3a Customer accounts: Google sign-in, username/email + password, address book; ERP "Shop Customers" page | Done (`create_shop_customers.sql`) |
| 3b Checkout (Razorpay + COD), My orders, public /track | Done (`create_orders.sql`) — online payment appears once Razorpay keys are on the server |
| 4 ERP order management + Delhivery (auto shipment, tracking, label, pickup) | Done — needs `Delhivery__Token` + `DELHIVERY_PICKUP_LOCATION` |
| 4b Phone OTP + passkeys | To do |
| 5 WhatsApp Cloud API order messages | To do |

## Pages & URLs (Nginx maps clean URLs to the html files)
| URL | File | Shows |
| :--- | :--- | :--- |
| `/` | `index.html` (`data-page="home"`) | **Products first**: slim strip (shop name, tagline, delivery / COD), **Anti-Tarnish band** (rail of `flag=tarnish` products, "Arriving soon" panel when none), large category tiles, product grid with tabs All / Anti-Tarnish (`pr_anti_tarnish_yn`) / New arrivals (`pr_new_arrival_yn`) / Offers (MRP > price) / Trending (`pr_featured_yn`) — a tab shows only when it has products — 24 per page + "Show more", brands |
| `/c/<category-slug>`, `/shop`, `/search?q=` | `shop.html` (`list`) | Breadcrumb, sub-category chips, filters (category drill-down, price, brand, filterable attributes with swatches, in stock), sort, "show more" paging. Filters live in the query string (`brands`, `values`, `min`, `max`, `stock`, `flag`, `sort`) |
| `/p/<product-slug>[?v=<pv_id>]` | `product.html` (`product`) | Gallery (variant photos first, zoom), option picker (sold-out combinations struck through), price/MRP/% off, "only N left" (< 6), qty, add / buy now / wishlist, perks (COD, return days), description, specs, related |
| `/cart` | `cart.html` | Lines re-priced by `POST /api/Store/getCart` (sold out / removed lines flagged, qty capped to stock, max 10) |
| `/wishlist` | `wishlist.html` | Saved items |
| `/checkout` | `checkout.html` (`checkout`) | Sign-in required. Address (pick / add, Delhivery PIN check), payment (online via Razorpay when configured; COD unless disabled, product not COD, over `SHOP_COD_MAX` or PIN without COD), review, totals from Constants. Place → cart emptied → Razorpay popup or order page |
| `/account/orders`, `/account/orders/<MZ…>` | `account.html` | Order list; order page with status stepper, Delhivery box (AWB, latest scan, expected date), Pay now / Cancel (until Confirmed), items, address, public timeline; refreshes every 2 min |
| `/track?no=` | `track.html` (`track`) | Order no. + delivery mobile → status, courier, items, timeline (no full address) |
| `/account/login`, `/account/register`, `/account`, `/account/addresses` | `account.html` (`account`) | Sign-in / create account (Google button when `SHOP_GOOGLE_CLIENT_ID` is set), profile + password, address book (PIN autofill from api.postalpincode.in, best effort). `?next=` only accepts same-site paths |

## Code
| File | Role |
| :--- | :--- |
| `js/shop.js` | One script: loads `/api/Public/getSite` (settings, 60 s sessionStorage) + `/api/Store/getCategories` (120 s), draws header (search suggestions with keyboard nav, mega menu, mobile drawer, cart/wishlist counts) and footer, then the page. Cart `mz_cart` / wishlist `mz_wish` in localStorage. **Every API value goes through `esc()`, links through `safeUrl()`** |
| `css/shop.css` | Styles; breakpoints 1024 (filters become a drawer) / 860 (mobile header) / 560 px (2-column grid) |
| `robots.txt` | Disallows /cart, /wishlist, /checkout, /account; sitemap |

SEO: per page title / description / canonical / robots (filtered or search listings = `noindex, follow`), JSON-LD `WebSite` + `SearchAction`, `BreadcrumbList`, `Product` with one `Offer` per variant. `/sitemap.xml` → `StoreController.sitemap` (categories + products; base `Shop:BaseUrl`, default https://shop.mizarafancy.com).

## API
- `StoreController` (`/api/Store/`, anonymous, rate limit "store" 300/min/IP) → `IStore` / `StoreRepository` (multi-result-set SPs → JSON):
  `GET getCategories`, `GET getBrands`, `GET getProducts?category&q&brands&values&min&max&stock=1&flag (featured | new | sale | tarnish)&sort&page&size` → `{meta, items, breadcrumb, categories, brands, facets}`, `GET getProduct?slug` → `{product, variants, options, images, specs, breadcrumb, related}` (404 when not online), `GET suggest?q`, `POST getCart {variants:[pv_id]}`, `GET sitemap`.
- Exempt from the origin gate in `Program.cs` like `/api/Public/` — **return only what `vw_ShopProducts` publishes: never cost, exact stock, or other private data.**
- Photos: `/api/Public/image/<file>` (uploaded in the ERP product form, or found by barcode). Photos from open product databases carry `pr_image_credit` / `pi_credit`, shown on the card and under the gallery photo (CC BY-SA).
- SQL: `db/create_shop.sql` — view `vw_ShopProducts` (visible = active + "sell online" + ≥ 1 active variant + category active & online), SPs `shopGetCategories`, `shopGetBrands`, `shopGetProducts`, `shopGetProduct`, `shopSuggest`, `shopGetCart`, `shopGetSitemap`.

## Customer accounts
- `StoreAccountController` (`/api/Store/account/`, anonymous; login/register/google/changePassword use rate limit "auth" 10/min/IP) → `IStoreAccount` / `StoreAccountRepository`; token helper `Services/CustomerAuth.cs` (singleton).
  `GET config` → `{googleClientId}`, `GET me`, `POST register`, `POST login {login, password}` (username or email), `POST google {credential}`, `POST logout`, `POST updateProfile`, `POST changePassword`, `GET addresses`, `POST saveAddress`, `POST deleteAddress {id}`. Errors come back as `{ok:false, message}` with 200.
- **Session**: HttpOnly + Secure + SameSite=Lax cookie `mz_c` (Path `/api/Store`, 30 days) holding a JWT signed with a key **derived** from `Jwt:Key` (HMAC "mizara-shop-customer-token-v1", issuer `mizara-shop`, audience `shop-customer`) — staff endpoints never accept it. Claims `cid` + `ver`; `sc_token_version` is checked every request, so changing the password or blocking a customer signs them out everywhere.
- **Passwords**: PBKDF2-SHA256, 310 000 iterations (`pbkdf2$sha256$iter$salt$hash`); ≥ 8 chars with a number or symbol; 5 wrong tries → 15 min lock; one generic "wrong username / email or password" message.
- **Google**: Google Identity Services button → `POST google` → `GoogleJsonWebSignature.ValidateAsync` (audience = `SHOP_GOOGLE_CLIENT_ID` constant; empty = Google sign-in off). Links to an existing customer by verified email, else creates one.
- **Addresses**: `ShopCustomerAddresses`, max 20, 6-digit PIN, 10-digit Indian mobile, first one is the default, delete = soft (`sca_active_yn`) so old orders keep their address.
- **ERP**: Online Shop › Shop Customers (`shop-customers`, `ShopCustomerController` `[Authorize]`): search, addresses, block / unblock.
- SQL: `db/create_shop_customers.sql`.

## Orders, payments, Delhivery
- SQL `db/create_orders.sql`: `ShopOrders` (address copied in, totals, parcel, courier fields), `ShopOrderItems`, `ShopOrderEvents` (timeline; `soe_public_yn` = shown to the customer). Statuses: Pending Payment → Placed → Confirmed → Ready to Ship (AWB) → Shipped → Out for Delivery → Delivered; Cancelled, RTO → Returned. Moves are forward-only (`fn_shopOrderRank`). Payment: Pending, Paid, COD, Collected, Cancelled, Refund Due, Refunded.
- Stock: taken in `shopPlaceOrder` (ledger "Online Order"), given back on cancel ("Order Cancel") and on Returned ("Return"). Unpaid online orders expire after `SHOP_PENDING_PAYMENT_MINS` (worker).
- `StoreOrderController` (`/api/Store/order/`, customer cookie): `GET config`, `GET serviceability?pin`, `POST place`, `POST pay`, `POST verify` (Razorpay signature), `POST razorpayWebhook` (`X-Razorpay-Signature`, events payment.captured / order.paid), `GET list`, `GET detail?no`, `POST cancel`, `GET track?no&phone` ("auth" rate limit on place/pay/cancel/track).
- `ShopOrderController` (ERP, `[Authorize]`) → page `shop-orders` (status tabs + counts, grid, order view: stepper, Delhivery box, label, refresh, cancel shipment, parcel size, send now, status change, notes public/staff, refunds, pickup booking). Top bar shows a "N new orders" badge (status Placed, polled every 60 s).
- `Services/DelhiveryClient.cs` (create shipment `/api/cmu/create.json`, track `/api/v1/packages/json/`, cancel `/api/p/edit`, label `/api/p/packing_slip`, pickup `/fm/request/new/`, PIN `/c/api/pin-codes/json/`; IST → ERP time −90 min), `Services/RazorpayClient.cs`, `Services/ShopOrderFlow.cs` (push / track / cancel + `ShopOrderWorker`: every 2 min expire unpaid, auto-push when `DELHIVERY_AUTO_PUSH = Y`, track AWBs not checked for 25 min). Status map: DL → Delivered (or Returned for RTO), RT → RTO, Dispatched → Out for Delivery, In Transit / Pending / picked → Shipped, Manifested → no change.
- **Server env (`/etc/mizara/mizara.env`, never in git / DB)**: `Delhivery__Token`, optional `Delhivery__BaseUrl` (staging https://staging-express.dlv.delhivery.com), `Razorpay__KeyId`, `Razorpay__KeySecret`, `Razorpay__WebhookSecret`. Constants (ERP): `SHOP_SHIPPING_FEE`, `SHOP_FREE_SHIPPING_ABOVE`, `SHOP_COD_ENABLED`, `SHOP_COD_FEE`, `SHOP_COD_MAX`, `SHOP_MIN_ORDER`, `SHOP_PENDING_PAYMENT_MINS`, `DELHIVERY_AUTO_PUSH`, `DELHIVERY_PICKUP_LOCATION`, `DELHIVERY_SHIPPING_MODE`, `DELHIVERY_DEFAULT_WEIGHT_G`, `SHOP_SELLER_NAME`.

## Publish
Nginx: API locations use `^~` so the `\.(png|jpg…)$` cache rule never catches `/api/Public/image/*.png` (that bug made product photos 404).

`.\deploy\publish-shop.ps1 -Server root@200.97.161.59` → `/var/www/mizara-shop`, stamps `?v=`, installs `snippets/mizara-shop.conf` (`deploy/nginx-shop-routes.conf`: API proxies, clean URLs, caching) and, first time, the site file `deploy/nginx-shop.conf` (`-Https` runs certbot). Catalogue changes need no publish.
