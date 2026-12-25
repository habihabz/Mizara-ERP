/* ============================================================
   MIZARA WEBSITE — content comes from the ERP
   (ERP > Website > Website Content / Website Products / Website Enquiries)

   GET  /api/Public/getSite              settings, slides, collections, featured products
   GET  /api/Public/getProducts?collection=<slug>
   GET  /api/Public/getShowcase           online-shop products for the home page (anti-tarnish, new, trending, offers)
   GET  /api/Public/image/<file>
   POST /api/Public/sendEnquiry          contact form
   Nginx on mizarafancy.com proxies /api/Public/ to the ERP API, so calls are same-origin.
   Every value from the API is escaped before it is put in the page.
   ============================================================ */
(function () {
  'use strict';

  var API = (window.MIZARA_API || '') + '/api/Public/';
  var PAGE = document.body.getAttribute('data-page') || 'home';
  var CACHE_KEY = 'mizara.site.v1', CACHE_MS = 60 * 1000;

  // ---------- Icons (line SVGs; collections pick one by key in the ERP) ----------
  var SVG = function (p) { return '<svg viewBox="0 0 24 24" aria-hidden="true">' + p + '</svg>'; };
  var ICONS = {
    gem: SVG('<path d="M7 3h10l4 6-9 12L3 9z"/><path d="M3 9h18M9.5 3L8 9l4 12 4-12-1.5-6"/>'),
    necklace: SVG('<path d="M4 4c0 7 3.6 10 8 10s8-3 8-10"/><circle cx="12" cy="17.5" r="3"/><circle cx="7" cy="11.5" r="1"/><circle cx="17" cy="11.5" r="1"/>'),
    ring: SVG('<circle cx="12" cy="15" r="6"/><path d="M9 6l3-3 3 3-3 3z"/>'),
    lipstick: SVG('<path d="M9 21h6V11H9zM10 11V7l4-3v7"/><path d="M8 21h8"/>'),
    leaf: SVG('<path d="M5 19C5 9 11 4 20 4c0 9-5 15-15 15z"/><path d="M5 19l8-8"/>'),
    perfume: SVG('<rect x="6" y="9" width="12" height="12" rx="2"/><path d="M10 9V6h4v3M9 3h6v3H9z"/>'),
    gift: SVG('<rect x="3" y="9" width="18" height="12" rx="1"/><path d="M3 13h18M12 9v12M12 9C10 5 6 5 6 7.5S10 9 12 9zm0 0c2-4 6-4 6-1.5S14 9 12 9z"/>'),
    bag: SVG('<path d="M5 8h14l-1 13H6z"/><path d="M9 8V6a3 3 0 0 1 6 0v2"/>'),
    star: SVG('<path d="M12 3l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.4l-5.2 2.7 1-5.8L3.5 9.2l5.9-.9z"/>'),
    phone: SVG('<path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2"/>'),
    mail: SVG('<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 7l9 6 9-6"/>'),
    pin: SVG('<path d="M12 21s-7-6.2-7-11a7 7 0 0 1 14 0c0 4.8-7 11-7 11z"/><circle cx="12" cy="10" r="2.5"/>'),
    chat: SVG('<path d="M4 5h16v11H8l-4 4z"/><path d="M8 10h8M8 13h5"/>'),
    shield: SVG('<path d="M12 2l7 3v6c0 5-3.5 9-7 11-3.5-2-7-6-7-11V5z"/><path d="M8.5 12l2.5 2.5 4.5-5"/>'),
    tag: SVG('<path d="M20 12l-8 8-9-9V3h8z"/><circle cx="7.5" cy="7.5" r="1.5"/>'),
    instagram: SVG('<rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><circle cx="17.5" cy="6.5" r="1"/>'),
    facebook: SVG('<path d="M14 8h3V4h-3a4 4 0 0 0-4 4v3H7v4h3v6h4v-6h3l1-4h-4V8z"/>'),
    tiktok: SVG('<path d="M14 3v11.5a3.5 3.5 0 1 1-3-3.46M14 3c.5 2.5 2.5 4.5 5 5"/>')
  };
  var WA_SVG = '<svg viewBox="0 0 32 32" aria-hidden="true"><path fill="currentColor" d="M16 3a13 13 0 0 0-11.2 19.6L3 29l6.6-1.7A13 13 0 1 0 16 3zm0 23.6c-2 0-4-.5-5.7-1.6l-.4-.2-3.9 1 1-3.8-.3-.4A10.6 10.6 0 1 1 16 26.6zm5.8-7.9c-.3-.2-1.9-.9-2.2-1s-.5-.2-.7.2-.8 1-1 1.2-.4.2-.7.1a8.7 8.7 0 0 1-4.3-3.8c-.3-.6.3-.5.9-1.7.1-.2 0-.4 0-.5l-1-2.4c-.3-.6-.5-.5-.7-.5h-.6c-.2 0-.6.1-.9.4s-1.2 1.1-1.2 2.8 1.2 3.2 1.4 3.4 2.4 3.6 5.8 5c2.2.9 3 1 4.1.8.7-.1 1.9-.8 2.2-1.5s.3-1.3.2-1.5-.3-.2-.6-.4z"/></svg>';

  // ---------- Helpers ----------
  function esc(v) {
    return String(v == null ? '' : v).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  // Only web links, mail/tel, or plain relative page links (never javascript: etc.)
  function safeUrl(u) {
    u = String(u || '').trim();
    if (!u) return '';
    if (/^https?:\/\//i.test(u) || /^(mailto|tel):/i.test(u)) return u;
    if (!/^[a-z][a-z0-9+.-]*:/i.test(u) && !/^\/\//.test(u)) return u;
    return '';
  }
  function $(id) { return document.getElementById(id); }
  function imgUrl(name) { return API + 'image/' + encodeURIComponent(name); }
  function digits(v) { return String(v || '').replace(/\D/g, ''); }
  function telHref(v) { return 'tel:' + String(v || '').replace(/[^\d+]/g, ''); }
  // "Title | Text" per line
  function pairs(text) {
    return String(text || '').split(/\r?\n/).map(function (l) { return l.trim(); }).filter(Boolean).map(function (l) {
      var i = l.indexOf('|');
      return i < 0 ? [l, ''] : [l.slice(0, i).trim(), l.slice(i + 1).trim()];
    });
  }
  function paragraphs(text) {
    return String(text || '').split(/\r?\n\s*\r?\n/).map(function (p) { return p.trim(); }).filter(Boolean);
  }
  function qs(name) { return new URLSearchParams(location.search).get(name) || ''; }
  function money(v) {
    var n = Number(v);
    return isNaN(n) ? '' : n.toLocaleString('en-IN', { minimumFractionDigits: n % 1 ? 2 : 0, maximumFractionDigits: 2 });
  }

  var S = {};                 // settings

  // ---------- SEO: title, meta, canonical, Open Graph, JSON-LD (schema.org) ----------
  function siteBase() {
    var u = safeUrl(S.site_url);
    return (/^https?:\/\//i.test(u) ? u : location.origin).replace(/\/+$/, '');
  }
  function brand() { return (S.shop_name || 'Mizara') + (S.seo_city ? ', ' + S.seo_city : ''); }
  function setMeta(attr, key, content) {
    if (!content) return;
    var m = document.head.querySelector('meta[' + attr + '="' + key + '"]');
    if (!m) { m = document.createElement('meta'); m.setAttribute(attr, key); document.head.appendChild(m); }
    m.setAttribute('content', content);
  }
  function setCanonical(href) {
    var l = document.head.querySelector('link[rel="canonical"]');
    if (!l) { l = document.createElement('link'); l.rel = 'canonical'; document.head.appendChild(l); }
    l.href = href;
  }
  // JSON via textContent: never parsed as HTML, so API text cannot break out of the script tag
  function jsonLd(id, data) {
    var s = document.getElementById(id);
    if (!s) { s = document.createElement('script'); s.type = 'application/ld+json'; s.id = id; document.head.appendChild(s); }
    s.textContent = JSON.stringify(data);
  }
  function seoPage(o) {
    var url = siteBase() + o.path;
    document.title = o.title;
    setCanonical(url);
    setMeta('name', 'description', o.description);
    setMeta('property', 'og:title', o.title);
    setMeta('property', 'og:description', o.description);
    setMeta('property', 'og:url', url);
    setMeta('property', 'og:site_name', S.shop_name || 'Mizara');
    setMeta('property', 'og:image', o.image || siteBase() + '/images/icon.png');
    setMeta('name', 'twitter:title', o.title);
    setMeta('name', 'twitter:description', o.description);

    var base = siteBase();
    var sameAs = ['instagram', 'facebook', 'tiktok'].map(function (k) { return safeUrl(S[k]); }).filter(function (u) { return /^https?:/i.test(u); });
    var store = {
      '@context': 'https://schema.org', '@type': 'Store', '@id': base + '/#store',
      name: S.shop_name || 'Mizara', url: base + '/', logo: base + '/images/logo.png', image: base + '/images/icon.png',
      description: S.meta_description || S.tagline || undefined,
      telephone: S.phone || undefined, email: S.email || undefined,
      address: S.address ? { '@type': 'PostalAddress', streetAddress: S.address, addressLocality: S.seo_city || undefined } : undefined,
      hasMap: 'https://www.google.com/maps?q=' + encodeURIComponent(S.map_query || S.address || S.shop_name || 'Mizara'),
      foundingDate: S.since_year || undefined,
      sameAs: sameAs.length ? sameAs : undefined
    };
    jsonLd('ld-store', store);

    if (o.crumbs) {
      jsonLd('ld-breadcrumb', {
        '@context': 'https://schema.org', '@type': 'BreadcrumbList',
        itemListElement: [['Home', base + '/']].concat(o.crumbs).map(function (c, i) {
          return { '@type': 'ListItem', position: i + 1, name: c[0], item: c[1] };
        })
      });
    }
  }
  function seoProducts(list, path) {
    if (!list || !list.length) return;
    var base = siteBase(), cur = (S.currency_code || 'INR').toUpperCase();
    jsonLd('ld-products', {
      '@context': 'https://schema.org', '@type': 'ItemList',
      itemListElement: list.slice(0, 50).map(function (p, i) {
        var prod = {
          '@type': 'Product', name: p.wp_name, description: p.wp_description || undefined,
          image: p.wp_image ? base + '/api/Public/image/' + encodeURIComponent(p.wp_image) : undefined,
          category: p.wp_collection_name || undefined, brand: { '@type': 'Brand', name: S.shop_name || 'Mizara' }
        };
        if (p.wp_price != null) {
          prod.offers = { '@type': 'Offer', price: Number(p.wp_price).toFixed(2), priceCurrency: cur,
            availability: p.wp_stock === 0 ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock',
            url: base + path, seller: { '@id': base + '/#store' } };
        }
        return { '@type': 'ListItem', position: i + 1, item: prod };
      })
    });
  }
  function priceText(v) {
    var sym = S.currency_symbol || '₹';
    return sym + (/[a-z]$/i.test(sym) ? ' ' : '') + money(v);
  }
  function waHref(msg) {
    var n = digits(S.whatsapp);
    if (!n) return 'contact.html';
    return 'https://wa.me/' + n + '?text=' + encodeURIComponent(msg || ('Hello ' + (S.shop_name || 'Mizara') + ', I would like to know more about '));
  }
  function setText(sel, v) {
    document.querySelectorAll(sel).forEach(function (el) { if (v) el.textContent = v; });
  }

  // ---------- Data ----------
  function getJson(url) {
    return fetch(url, { headers: { 'Accept': 'application/json' } }).then(function (r) {
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return r.json();
    });
  }
  function loadSite() {
    try {
      var c = JSON.parse(sessionStorage.getItem(CACHE_KEY) || 'null');
      if (c && Date.now() - c.t < CACHE_MS) return Promise.resolve(c.d);
    } catch (e) { /* ignore */ }
    return getJson(API + 'getSite').then(function (d) {
      try { sessionStorage.setItem(CACHE_KEY, JSON.stringify({ t: Date.now(), d: d })); } catch (e) { /* ignore */ }
      return d;
    });
  }

  // ---------- Shell: header, footer, WhatsApp button ----------
  // The site shows what we carry; buying is in the store or online at the shop site (no product pages here).
  var NAV = [['home', 'index.html', 'Home'], ['about', 'about.html', 'About Us'], ['contact', 'contact.html', 'Contact Us']];
  // Online shop (separate site); setting "shop_url" can change it.
  function shopUrl() { return safeUrl(S.shop_url) || 'https://shop.mizarafancy.com'; }
  var BAG_SVG = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 7h12l-1 13H7z"/><path d="M9 7a3 3 0 0 1 6 0"/></svg>';

  function renderShell(site) {
    var cols = (site && site.collections) || [];
    var name = S.shop_name || 'Mizara';

    if (S.announcement) {
      var bar = document.createElement('div');
      bar.className = 'announce';
      bar.textContent = S.announcement;
      document.body.insertBefore(bar, document.body.firstChild);
      document.body.classList.add('has-announce');
      var setH = function () {
        var h = window.scrollY > 20 ? 0 : bar.offsetHeight;
        document.documentElement.style.setProperty('--announce-h', h + 'px');
      };
      window.addEventListener('scroll', setH, { passive: true }); window.addEventListener('resize', setH); setH();
    }

    $('site-header').outerHTML =
      '<header class="site-header" id="top"><div class="container header-inner">' +
      '<a href="index.html" class="brand" aria-label="' + esc(name) + ' home"><img src="images/logo-light.png" alt="' + esc(name) + '" width="160" height="50"></a>' +
      '<nav class="main-nav" id="mainNav" aria-label="Main">' +
      NAV.map(function (n) { return '<a href="' + n[1] + '"' + (n[0] === PAGE ? ' class="active" aria-current="page"' : '') + '>' + n[2] + '</a>'; }).join('') +
      '<a class="nav-shop" href="' + esc(shopUrl()) + '">' + BAG_SVG + 'Shop</a>' +
      '</nav>' +
      '<a class="btn btn-gold btn-sm header-cta" href="' + esc(waHref()) + '" target="_blank" rel="noopener">WhatsApp Us</a>' +
      '<button class="nav-toggle" id="navToggle" aria-label="Open menu" aria-expanded="false"><span></span><span></span><span></span></button>' +
      '</div></header>';

    var socials = ['instagram', 'facebook', 'tiktok'].filter(function (k) { return safeUrl(S[k]); }).map(function (k) {
      return '<a href="' + esc(safeUrl(S[k])) + '" target="_blank" rel="noopener" aria-label="' + k + '">' + ICONS[k] + '</a>';
    }).join('');

    $('site-footer').outerHTML =
      '<footer class="site-footer"><div class="container footer-grid">' +
      '<div><img src="images/logo-light.png" alt="' + esc(name) + '" class="footer-logo" loading="lazy">' +
      '<p class="muted">' + esc(S.tagline) + '</p><div class="socials">' + socials + '</div></div>' +
      '<div><h4>Explore</h4><ul class="links">' + NAV.map(function (n) { return '<li><a href="' + n[1] + '">' + n[2] + '</a></li>'; }).join('') +
      '<li><a href="' + esc(shopUrl()) + '">Shop online</a></li></ul></div>' +
      '<div><h4>Categories</h4><ul class="links">' + cols.slice(0, 6).map(function (c) {
        return '<li><a href="' + esc(shopUrl()) + '">' + esc(c.wc_name) + '</a></li>';
      }).join('') + '</ul></div>' +
      '<div><h4>Contact</h4><p class="muted">' + esc(S.address) + '</p>' +
      (S.phone ? '<p><a href="' + esc(telHref(S.phone)) + '">' + esc(S.phone) + '</a></p>' : '') +
      (S.email ? '<p><a href="mailto:' + esc(S.email) + '">' + esc(S.email) + '</a></p>' : '') + '</div>' +
      '</div><div class="container footer-bottom"><span>&copy; ' + new Date().getFullYear() + ' ' + esc(name) + '. All rights reserved.</span>' +
      '<a href="https://erp.mizarafancy.com" class="staff-link" rel="nofollow">Staff login</a></div></footer>' +
      '<a class="wa-float" href="' + esc(waHref()) + '" target="_blank" rel="noopener" aria-label="Chat on WhatsApp">' + WA_SVG + '</a>';

    // sticky header + mobile menu
    var header = document.querySelector('.site-header');
    var onScroll = function () { header.classList.toggle('scrolled', window.scrollY > 20 || PAGE !== 'home'); };
    window.addEventListener('scroll', onScroll, { passive: true }); onScroll();
    var toggle = $('navToggle'), nav = $('mainNav');
    toggle.addEventListener('click', function () {
      var open = nav.classList.toggle('open');
      toggle.setAttribute('aria-expanded', open);
    });

    if (S.meta_description) {
      var m = document.querySelector('meta[name="description"]');
      if (m) m.setAttribute('content', S.meta_description);
    }
  }

  // Fill [data-s="key"] text, [data-tel] / [data-mail] / [data-wa] links
  function fillCommon() {
    document.querySelectorAll('[data-s]').forEach(function (el) {
      var v = S[el.getAttribute('data-s')];
      if (v) el.textContent = v;
    });
    document.querySelectorAll('[data-tel]').forEach(function (a) { if (S.phone) a.href = telHref(S.phone); });
    document.querySelectorAll('[data-mail]').forEach(function (a) { if (S.email) a.href = 'mailto:' + S.email; });
    document.querySelectorAll('[data-wa]').forEach(function (a) { a.href = waHref(); a.target = '_blank'; a.rel = 'noopener'; });
  }

  function renderHours(id) {
    var t = $(id);
    if (!t) return;
    var rows = pairs(S.hours);
    if (!rows.length) return;
    t.innerHTML = rows.map(function (r) { return '<tr><td>' + esc(r[0]) + '</td><td>' + esc(r[1]) + '</td></tr>'; }).join('');
  }

  function renderMap(frameId, btnId) {
    var q = encodeURIComponent(S.map_query || S.address || S.shop_name || 'Mizara');
    var f = $(frameId), b = $(btnId);
    if (f) f.src = 'https://www.google.com/maps?q=' + q + '&output=embed';
    if (b) b.href = 'https://www.google.com/maps/dir/?api=1&destination=' + q;
  }

  // ---------- Building blocks ----------
  // A category we carry (ERP: Website Content > Collections). Opens the online shop.
  function collectionCard(c) {
    var media = c.wc_image
      ? '<div class="card-photo"><img src="' + esc(imgUrl(c.wc_image)) + '" alt="' + esc(c.wc_name) + '" loading="lazy"></div>'
      : '<span class="card-ico">' + (ICONS[c.wc_icon] || ICONS.gem) + '</span>';
    return '<a class="card reveal" href="' + esc(shopUrl()) + '">' + media +
      '<h3>' + esc(c.wc_name) + '</h3><p>' + esc(c.wc_description) + '</p>' +
      '<span class="more">Shop online &rarr;</span></a>';
  }
  // Old links to the removed collections page go to the online shop instead.
  function fixLink(link) { return /^collections\.html/i.test(link) ? shopUrl() : link; }
  function fixText(text) { return /collection/i.test(text) ? 'Shop online' : text; }

  // Colour options from the ERP (JSON [{name, hex, image}]); only safe values pass.
  function colorsOf(p) {
    var list = [];
    try { list = JSON.parse(p.wp_colors || '[]'); } catch (e) { list = []; }
    if (!Array.isArray(list)) return [];
    return list.filter(function (c) { return c && c.name; }).slice(0, 12).map(function (c) {
      return {
        name: String(c.name).slice(0, 30),
        hex: /^#[0-9a-f]{6}$/i.test(c.hex || '') ? c.hex : '#cccccc',
        image: /^[\w.-]{1,100}$/.test(c.image || '') ? c.image : ''
      };
    });
  }
  function stockHtml(n) {
    if (n == null) return '';
    n = Number(n);
    if (n <= 0) return '<span class="stock out">Out of stock</span>';
    if (n <= 5) return '<span class="stock low">Only ' + n + ' left</span>';
    return '<span class="stock in">In stock</span>';
  }
  function waMsg(name, colour) {
    return 'Hello ' + (S.shop_name || 'Mizara') + ', I am interested in "' + name + '"' + (colour ? ' (colour: ' + colour + ')' : '') + '. Is it available?';
  }

  function productCard(p, iconKey) {
    var media = p.wp_image
      ? '<img src="' + esc(imgUrl(p.wp_image)) + '" alt="' + esc(p.wp_name) + '" loading="lazy">'
      : '<span class="ph">' + (ICONS[iconKey] || ICONS.gem) + '</span>';
    var old = p.wp_price != null && p.wp_old_price != null && Number(p.wp_old_price) > Number(p.wp_price) ? Number(p.wp_old_price) : 0;
    var off = old ? Math.round((old - Number(p.wp_price)) * 100 / old) : 0;
    var price = p.wp_price == null
      ? '<div class="price ask">Ask for price</div>'
      : '<div class="price">' + priceText(p.wp_price) + (old ? '<s>' + priceText(old) + '</s>' : '') +
        (off >= 5 ? '<span class="off">' + off + '% off</span>' : '') + '</div>';
    var cols = colorsOf(p);
    var sw = cols.length
      ? '<div class="swatches" role="group" aria-label="Colours">' + cols.map(function (c) {
          return '<button type="button" class="swatch" style="background:' + c.hex + '" title="' + esc(c.name) + '" aria-label="' + esc(c.name) + '"' +
            ' data-colour="' + esc(c.name) + '"' + (c.image ? ' data-img="' + esc(imgUrl(c.image)) + '"' : '') + '></button>';
        }).join('') + '<span class="swatch-name">' + cols.length + ' colour' + (cols.length > 1 ? 's' : '') + '</span></div>'
      : '';
    return '<article class="product reveal" data-name="' + esc(p.wp_name) + '"' + (p.wp_image ? ' data-img="' + esc(imgUrl(p.wp_image)) + '"' : '') + '>' +
      '<div class="product-img' + (p.wp_image && p.wp_image_credit ? ' packshot' : '') + '">' + media + (p.wp_badge ? '<span class="badge">' + esc(p.wp_badge) + '</span>' : '') +
      (p.wp_stock === 0 ? '<span class="sold-out">Sold out</span>' : '') +
      (p.wp_image && p.wp_image_credit ? '<span class="photo-credit">' + esc(p.wp_image_credit) + '</span>' : '') + '</div>' +
      '<div class="product-body">' +
      ((p.wp_brand || p.wp_collection_name) ? '<span class="product-cat">' + esc(p.wp_brand || p.wp_collection_name) + '</span>' : '') +
      '<h3>' + esc(p.wp_name) + '</h3><p>' + esc(p.wp_description) + '</p>' + sw +
      '<div class="price-row">' + price + stockHtml(p.wp_stock) + '</div>' +
      '<div class="product-actions">' +
      '<a class="btn btn-gold btn-wa" href="' + esc(waHref(waMsg(p.wp_name))) + '" target="_blank" rel="noopener">' + WA_SVG + '<span>Order<span class="wa-long"> on WhatsApp</span></span></a>' +
      '<a class="btn btn-outline btn-enq" href="contact.html?product=' + p.wp_id + '&amp;name=' + encodeURIComponent(p.wp_name) + '#enquiry">Enquire</a>' +
      '</div></div></article>';
  }

  // Colour swatch: show that colour's photo (if any), name it, and put it in the WhatsApp message.
  document.addEventListener('click', function (e) {
    var b = e.target.closest ? e.target.closest('.swatch') : null;
    if (!b) return;
    var card = b.closest('.product');
    if (!card) return;
    var on = !b.classList.contains('on');
    card.querySelectorAll('.swatch.on').forEach(function (x) { x.classList.remove('on'); });
    if (on) b.classList.add('on');
    var colour = on ? b.getAttribute('data-colour') : '';
    var img = card.querySelector('.product-img img');
    var src = on && b.getAttribute('data-img') ? b.getAttribute('data-img') : card.getAttribute('data-img');
    if (img && src) img.src = src;
    var nameEl = card.querySelector('.swatch-name');
    var total = card.querySelectorAll('.swatch').length;
    if (nameEl) nameEl.textContent = colour || (total + ' colour' + (total > 1 ? 's' : ''));
    var wa = card.querySelector('.btn-wa');
    if (wa) wa.href = waHref(waMsg(card.getAttribute('data-name'), colour));
  });

  function iconFor(p, cols) {
    var c = (cols || []).filter(function (x) { return x.wc_id === p.wp_collection; })[0];
    return c ? c.wc_icon : 'gem';
  }

  // ---------- Online-shop products (home showcase) ----------
  // Card data comes from the shop catalog (public fields only); every card opens the product in the online shop.
  function shopProductUrl(p) { return shopUrl().replace(/\/+$/, '') + '/p/' + encodeURIComponent(p.pr_slug || ''); }
  function shopCard(p, opts) {
    opts = opts || {};
    var price = Number(p.pr_price), mrp = Number(p.pr_mrp);
    var off = mrp > price && price > 0 ? Math.round((mrp - price) * 100 / mrp) : 0;
    var pics = p.pr_image
      ? '<img src="' + esc(imgUrl(p.pr_image)) + '" alt="' + esc(p.pr_name) + '" loading="lazy">' +
        (p.pr_image2 ? '<img class="alt" src="' + esc(imgUrl(p.pr_image2)) + '" alt="" loading="lazy">' : '')
      : '<span class="ph">' + ICONS.gem + '</span>';
    var badges = (p.pr_anti_tarnish_yn === 'Y' && !opts.noAt ? '<span class="pb at">Anti-tarnish</span>' : '') +
      (off >= 5 ? '<span class="pb off">' + off + '% off</span>' : '') +
      (p.pr_new_arrival_yn === 'Y' ? '<span class="pb">New</span>' : '');
    return '<a class="pcard' + (opts.cls ? ' ' + opts.cls : '') + '" href="' + esc(shopProductUrl(p)) + '">' +
      '<span class="pcard-img">' + pics + '<span class="pbadges">' + badges + '</span><span class="pcard-cta">View in shop &rarr;</span></span>' +
      '<span class="pcard-body">' + (p.pr_category_name || p.pr_brand_name ? '<span class="pcard-cat">' + esc(p.pr_brand_name || p.pr_category_name) + '</span>' : '') +
      '<span class="pcard-name">' + esc(p.pr_name) + '</span>' +
      '<span class="pcard-price">' + (price > 0 ? priceText(price) : '') + (off >= 5 ? '<s>' + priceText(mrp) + '</s>' : '') + '</span></span></a>';
  }
  // Horizontal rail with arrows (and gentle auto-scroll that stops when the visitor touches it)
  function initRail(rail, nav) {
    if (!rail) return;
    var step = function () { var c = rail.querySelector('.pcard'); return c ? c.getBoundingClientRect().width + 18 : 280; };
    var update = function () {
      if (!nav) return;
      nav.hidden = rail.scrollWidth <= rail.clientWidth + 4;
    };
    if (nav) nav.addEventListener('click', function (e) {
      var b = e.target.closest('.rail-btn'); if (!b) return;
      stop();
      rail.scrollBy({ left: step() * Number(b.getAttribute('data-dir')), behavior: 'smooth' });
    });
    var timer = null;
    function stop() { clearInterval(timer); timer = null; }
    if (!window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      timer = setInterval(function () {
        if (rail.scrollLeft + rail.clientWidth >= rail.scrollWidth - 4) rail.scrollTo({ left: 0, behavior: 'smooth' });
        else rail.scrollBy({ left: step(), behavior: 'smooth' });
      }, 4200);
      ['pointerdown', 'wheel', 'touchstart', 'mouseenter', 'focusin'].forEach(function (ev) { rail.addEventListener(ev, stop, { passive: true }); });
    }
    window.addEventListener('resize', update); update();
  }
  function seoShopItems(list) {
    if (!list || !list.length) return;
    var cur = (S.currency_code || 'INR').toUpperCase(), base = siteBase();
    jsonLd('ld-products', {
      '@context': 'https://schema.org', '@type': 'ItemList',
      itemListElement: list.slice(0, 30).map(function (p, i) {
        return { '@type': 'ListItem', position: i + 1, url: shopProductUrl(p), item: {
          '@type': 'Product', name: p.pr_name, url: shopProductUrl(p),
          image: p.pr_image ? base + '/api/Public/image/' + encodeURIComponent(p.pr_image) : undefined,
          category: p.pr_category_name || undefined,
          offers: Number(p.pr_price) > 0 ? { '@type': 'Offer', price: Number(p.pr_price).toFixed(2), priceCurrency: cur,
            availability: p.pr_in_stock === 'N' ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock', url: shopProductUrl(p) } : undefined } };
      })
    });
  }
  function homeShowcase() {
    if ($('atShop')) $('atShop').href = shopUrl().replace(/\/+$/, '') + '/shop?flag=tarnish';
    if ($('freshShop')) $('freshShop').href = shopUrl();
    getJson(API + 'getShowcase').then(function (d) {
      d = d || {};
      var at = d.anti_tarnish || [];
      if (at.length) {
        $('atRail').innerHTML = at.map(function (p) { return shopCard(p, { noAt: true, cls: 'dark' }); }).join('');
        initRail($('atRail'), $('atNav'));
      }
      var tabs = [['New arrivals', d.new_arrivals || []], ['Trending', d.trending || []], ['Offers', d.offers || []]]
        .filter(function (t) { return t[1].length; });
      if (tabs.length) {
        $('fresh').hidden = false;
        var show = function (i) {
          $('freshGrid').innerHTML = tabs[i][1].map(function (p) { return shopCard(p); }).join('');
          document.querySelectorAll('#freshTabs button').forEach(function (b, j) { b.classList.toggle('on', j === i); b.setAttribute('aria-selected', j === i); });
        };
        $('freshTabs').innerHTML = tabs.length > 1 ? tabs.map(function (t, i) {
          return '<button type="button" role="tab" data-i="' + i + '">' + esc(t[0]) + '</button>';
        }).join('') : '';
        $('freshTabs').onclick = function (e) { var b = e.target.closest('button'); if (b) show(Number(b.getAttribute('data-i'))); };
        show(0);
      }
      seoShopItems(at.concat((tabs[0] || [0, []])[1]));
      reveal();
    }).catch(function () { /* showcase is optional: the page works without it */ });
  }

  function whyBlock(id) {
    var el = $(id), items = pairs(S.why_points);
    if (!el || !items.length) return;
    el.innerHTML = items.map(function (w, i) {
      return '<div class="why-item reveal"><span class="num">' + String(i + 1).padStart(2, '0') + '</span><h3>' + esc(w[0]) + '</h3><p>' + esc(w[1]) + '</p></div>';
    }).join('');
  }

  // ---------- Pages ----------
  function pageHome(site) {
    // Slides: the built-in Anti-Tarnish slide (index.html) stays first; ERP slides follow it
    var slides = site.slides || [];
    var hero = $('hero');
    if (slides.length && hero) {
      var html = slides.map(function (s, i) {
        i = i + 1;   // after the anti-tarnish slide: no slide here carries the page's <h1>
        var btnText = fixText(s.sl_button_text || 'WhatsApp Us');
        var link = fixLink(safeUrl(s.sl_button_link)) || waHref();
        var ext = /^https?:/i.test(link);
        return '<div class="slide ' + (s.sl_image ? 'has-photo' : 'slide-alt-' + (i % 3 + 1)) + '"' +
          (s.sl_image ? ' style="background-image:url(\'' + esc(imgUrl(s.sl_image)) + '\')"' : '') + '>' +
          '<div class="container slide-content">' +
          (s.sl_eyebrow ? '<p class="eyebrow">' + esc(s.sl_eyebrow) + '</p>' : '') +
          '<h2 class="slide-title">' + esc(s.sl_title) + '</h2>' +
          (s.sl_subtitle ? '<p class="lead">' + esc(s.sl_subtitle) + '</p>' : '') +
          '<a class="btn btn-gold" href="' + esc(link) + '"' + (ext ? ' target="_blank" rel="noopener"' : '') + '>' + esc(btnText) + '</a>' +
          '</div></div>';
      }).join('');
      var first = hero.querySelector('.slide');
      if (first) first.insertAdjacentHTML('afterend', html); else hero.insertAdjacentHTML('afterbegin', html);
    }
    startSlider();

    // About snippet
    var about = paragraphs(S.about_text);
    if (about.length) $('aboutSnippet').textContent = about[0];

    // Collections
    var cols = site.collections || [];
    if (cols.length) $('homeCollections').innerHTML = cols.slice(0, 6).map(collectionCard).join('');

    // Visit / shop buttons under the categories
    var q = encodeURIComponent(S.map_query || S.address || S.shop_name || 'Mizara');
    if ($('catVisit')) $('catVisit').href = 'https://www.google.com/maps/dir/?api=1&destination=' + q;
    if ($('catShop')) $('catShop').href = shopUrl();

    whyBlock('whyGrid');
    renderHours('hoursTable');
    renderMap('mapFrame', 'directionsBtn');
    homeShowcase();

    var photo = slides.filter(function (s) { return s.sl_image; })[0];
    seoPage({
      path: '/',
      title: S.seo_title || (brand() + ' – ' + (S.tagline || 'Jewellery, Cosmetics & Perfumes')),
      description: S.meta_description,
      image: photo ? siteBase() + '/api/Public/image/' + encodeURIComponent(photo.sl_image) : null
    });
  }

  function pageAbout(site) {
    seoPage({
      path: '/about.html',
      title: 'About Us – ' + brand(),
      description: paragraphs(S.about_text)[0] || S.meta_description,
      crumbs: [['About Us', siteBase() + '/about.html']]
    });
    var paras = paragraphs(S.about_text);
    if (paras.length) $('story').innerHTML = paras.map(function (p) { return '<p>' + esc(p) + '</p>'; }).join('');
    var since = parseInt(S.since_year, 10), years = since ? new Date().getFullYear() - since : 0;
    $('statYears').textContent = years > 0 ? years + '+' : (since || '—');
    $('statYearsLabel').textContent = years > 0 ? 'years serving our customers' : 'the year we opened';
    $('statCollections').textContent = (site.collections || []).length;
    document.querySelectorAll('[data-shop]').forEach(function (a) { a.href = shopUrl(); });
    var items = (site.collections || []).reduce(function (s, c) { return s + (c.wc_product_count || 0); }, 0);
    $('statItems').textContent = items ? items + '+' : '100s';

    var pr = pairs(S.about_promise);
    if (pr.length) {
      $('promiseCards').innerHTML = pr.map(function (p) {
        return '<div class="promise-card reveal"><h3>' + esc(p[0]) + '</h3><p>' + esc(p[1]) + '</p></div>';
      }).join('');
    }
    whyBlock('whyGrid');
  }

  function pageCollections(site) {
    var cols = site.collections || [];
    var slug = qs('c').toLowerCase();
    var cur = cols.filter(function (c) { return c.wc_slug === slug; })[0];
    if (slug && !cur) slug = '';

    $('chips').innerHTML = '<a class="chip' + (!slug ? ' active' : '') + '" href="collections.html">All</a>' +
      cols.map(function (c) {
        return '<a class="chip' + (c.wc_slug === slug ? ' active' : '') + '" href="collections.html?c=' + encodeURIComponent(c.wc_slug) + '">' + esc(c.wc_name) + '</a>';
      }).join('');

    var path = cur ? '/collections.html?c=' + encodeURIComponent(cur.wc_slug) : '/collections.html';
    seoPage({
      path: path,
      title: (cur ? cur.wc_name : 'Collections') + ' – ' + brand(),
      description: cur ? (cur.wc_description || S.meta_description)
        : 'Browse ' + cols.map(function (c) { return c.wc_name; }).slice(0, 6).join(', ') + ' at ' + brand() + '.',
      image: cur && cur.wc_image ? siteBase() + '/api/Public/image/' + encodeURIComponent(cur.wc_image) : null,
      crumbs: [['Collections', siteBase() + '/collections.html']].concat(cur ? [[cur.wc_name, siteBase() + path]] : [])
    });

    if (cur) {
      $('pageTitle').textContent = cur.wc_name;
      $('pageSub').textContent = cur.wc_description || '';
      $('crumbCurrent').innerHTML = '<a href="collections.html">Collections</a> / ' + esc(cur.wc_name);
      $('allCollections').hidden = true;
    } else {
      $('collectionGrid').innerHTML = cols.map(collectionCard).join('');
    }

    var grid = $('productGrid');
    grid.innerHTML = '<p class="empty-note">Loading…</p>';
    getJson(API + 'getProducts' + (slug ? '?collection=' + encodeURIComponent(slug) : '')).then(function (list) {
      $('productsTitle').textContent = cur ? 'In this collection' : 'All products';
      seoProducts(list, path);
      grid.innerHTML = list.length
        ? list.map(function (p) { return productCard(p, iconFor(p, cols)); }).join('')
        : '<p class="empty-note" style="grid-column:1/-1">New pieces are being added. Visit the shop or <a href="' + esc(waHref()) + '" target="_blank" rel="noopener">message us on WhatsApp</a> to see the full range.</p>';
      reveal();
    }).catch(function () {
      grid.innerHTML = '<p class="empty-note" style="grid-column:1/-1">Could not load products right now. Please try again shortly.</p>';
    });
  }

  function pageContact() {
    seoPage({
      path: '/contact.html',
      title: 'Contact Us – ' + brand(),
      description: 'Visit or contact ' + brand() + (S.address ? ': ' + S.address : '') + '. ' + (S.phone ? 'Call ' + S.phone + '. ' : '') + 'Opening hours, directions and WhatsApp.',
      crumbs: [['Contact Us', siteBase() + '/contact.html']]
    });
    if (S.whatsapp) { $('cardWaText').textContent = '+' + digits(S.whatsapp); }
    renderHours('hoursTable');
    renderMap('mapFrame', 'directionsBtn');

    var form = $('enquiryForm');
    var product = parseInt(qs('product'), 10) || null;
    var pname = qs('name');
    if (pname) form.elements.we_subject.value = 'About: ' + pname.slice(0, 140);

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var msg = $('formMsg'), btn = form.querySelector('button[type=submit]');
      var data = {
        we_name: form.elements.we_name.value.trim(),
        we_phone: form.elements.we_phone.value.trim(),
        we_email: form.elements.we_email.value.trim(),
        we_subject: form.elements.we_subject.value.trim(),
        we_message: form.elements.we_message.value.trim(),
        we_product: product,
        website: form.elements.website.value
      };
      msg.className = 'form-msg';
      if (!data.we_name || !data.we_message) { msg.textContent = 'Please enter your name and message.'; msg.className = 'form-msg err'; return; }
      if (!data.we_phone && !data.we_email) { msg.textContent = 'Please give a phone number or email so we can reply.'; msg.className = 'form-msg err'; return; }

      btn.disabled = true;
      fetch(API + 'sendEnquiry', {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data)
      }).then(function (r) {
        return r.json().catch(function () { return {}; }).then(function (j) { return { ok: r.ok, status: r.status, j: j }; });
      }).then(function (res) {
        if (res.ok) {
          msg.textContent = res.j.message || 'Thank you! We will get back to you soon.';
          msg.className = 'form-msg ok';
          form.reset();
        } else {
          msg.textContent = res.status === 429 ? 'You have sent several messages already. Please wait a few minutes, or WhatsApp us.'
            : (res.j.message || 'Sorry, your message could not be sent. Please call or WhatsApp us.');
          msg.className = 'form-msg err';
        }
      }).catch(function () {
        msg.textContent = 'Sorry, your message could not be sent. Please call or WhatsApp us.';
        msg.className = 'form-msg err';
      }).then(function () { btn.disabled = false; });
    });
  }

  // ---------- Slider + reveal ----------
  function startSlider() {
    var slides = document.querySelectorAll('#hero .slide');
    if (!slides.length) return;
    var cur = 0, timer;
    $('slideTotal').textContent = slides.length;
    $('heroControls').hidden = slides.length < 2;
    function show(i) {
      slides[cur].classList.remove('is-active');
      cur = (i + slides.length) % slides.length;
      slides[cur].classList.add('is-active');
      $('slideNo').textContent = cur + 1;
    }
    function restart() { clearInterval(timer); timer = setInterval(function () { show(cur + 1); }, 6000); }
    $('prevSlide').onclick = function () { show(cur - 1); restart(); };
    $('nextSlide').onclick = function () { show(cur + 1); restart(); };
    if (slides.length > 1 && !window.matchMedia('(prefers-reduced-motion: reduce)').matches) restart();
  }

  var io = 'IntersectionObserver' in window ? new IntersectionObserver(function (entries) {
    entries.forEach(function (e) { if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); } });
  }, { threshold: 0.1 }) : null;
  function reveal() {
    document.querySelectorAll('.reveal:not(.in)').forEach(function (el) { io ? io.observe(el) : el.classList.add('in'); });
  }

  // ---------- Go ----------
  function run(site) {
    site = site || { settings: {}, slides: [], collections: [], featured: [] };
    S = site.settings || {};
    renderShell(site);
    fillCommon();
    try {
      if (PAGE === 'home') pageHome(site);
      else if (PAGE === 'about') pageAbout(site);
      else if (PAGE === 'collections') pageCollections(site);
      else if (PAGE === 'contact') pageContact(site);
    } catch (e) {
      if (window.console) console.error(e);
    }
    reveal();
  }

  loadSite().then(run, function () { run(null); });
})();
