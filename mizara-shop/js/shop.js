/*
  Mizara online shop (shop.mizarafancy.com) — one script for every page, chosen by <body data-page>.
  Data: /api/Store/* (StoreController: categories, products, product, suggestions, cart check)
        /api/Public/getSite (shop details + slides, managed in ERP > Website), /api/Public/image/<file> (photos).
  Cart and wishlist live in localStorage; prices are re-checked with the server on the cart page.
  Every value from the API is escaped with esc() and links pass safeUrl() — keep it that way.
*/
(function () {
  'use strict';

  const API = '/api';
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
  const enc = encodeURIComponent;
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const imgUrl = f => f ? `${API}/Public/image/${enc(f)}` : '';
  const absUrl = path => location.origin + path;
  const safeUrl = u => {
    u = String(u ?? '').trim();
    return /^(https?:\/\/|\/(?!\/)|mailto:|tel:)/i.test(u) ? u : '';
  };

  let S = {};          // shop settings (ERP > Website Content)
  let SITE = { slides: [] };
  let CATS = [];       // online category tree (flat, tree order)
  let ME = null;       // signed-in customer (GET /api/Store/account/me), null = guest

  /* ---------- icons (inline SVG, stroke = currentColor) ---------- */
  const svg = (d, extra = '') => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" ${extra}>${d}</svg>`;
  const I = {
    search: svg('<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>'),
    heart: svg('<path d="M20.8 4.6a5.5 5.5 0 0 0-7.8 0L12 5.7l-1-1.1a5.5 5.5 0 0 0-7.8 7.8l1 1.1L12 21l7.8-7.5 1-1.1a5.5 5.5 0 0 0 0-7.8z"/>'),
    bag: svg('<path d="M6 7h12l1 14H5L6 7z"/><path d="M9 7a3 3 0 0 1 6 0"/>'),
    user: svg('<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>'),
    menu: svg('<path d="M3 6h18M3 12h18M3 18h18"/>'),
    truck: svg('<path d="M1 4h13v12H1zM14 8h4l4 4v4h-8"/><circle cx="5.5" cy="18.5" r="2"/><circle cx="18.5" cy="18.5" r="2"/>'),
    shield: svg('<path d="M12 2 4 5v6c0 5 3.4 9.4 8 11 4.6-1.6 8-6 8-11V5l-8-3z"/><path d="m9 12 2 2 4-4"/>'),
    cash: svg('<rect x="2" y="6" width="20" height="12" rx="2"/><circle cx="12" cy="12" r="2.5"/><path d="M6 10v4M18 10v4"/>'),
    ret: svg('<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/>'),
    gem: svg('<path d="M6 3h12l3 6-9 12L3 9l3-6z"/><path d="M3 9h18M9 3l3 6 3-6M12 9v12"/>'),
    box: svg('<path d="M21 8 12 3 3 8v8l9 5 9-5V8z"/><path d="m3 8 9 5 9-5M12 13v8"/>'),
    spark: svg('<path d="M12 2l2.2 6.8L21 11l-6.8 2.2L12 20l-2.2-6.8L3 11l6.8-2.2z"/>'),
    sad: svg('<circle cx="12" cy="12" r="9"/><path d="M8 15s1.5-1.5 4-1.5 4 1.5 4 1.5M9 9.5h.01M15 9.5h.01"/>'),
    wa: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M17.5 14.4c-.3-.1-1.8-.9-2-1-.3-.1-.5-.1-.7.1-.2.3-.8 1-.9 1.2-.2.2-.3.2-.6.1-.3-.1-1.3-.5-2.4-1.5-.9-.8-1.5-1.8-1.7-2.1-.2-.3 0-.5.1-.6l.4-.5c.2-.2.2-.3.3-.5.1-.2 0-.4 0-.5l-.9-2.2c-.2-.6-.5-.5-.7-.5h-.6c-.2 0-.5.1-.8.4-.3.3-1 1-1 2.5s1.1 2.9 1.2 3.1c.1.2 2.1 3.2 5.1 4.5.7.3 1.3.5 1.7.6.7.2 1.4.2 1.9.1.6-.1 1.8-.7 2-1.4.2-.7.2-1.3.2-1.4-.1-.1-.3-.2-.6-.4zM12 21.8c-1.8 0-3.5-.5-5-1.4l-.4-.2-3.7 1 1-3.6-.2-.4C2.7 15.6 2.2 13.8 2.2 12 2.2 6.6 6.6 2.2 12 2.2S21.8 6.6 21.8 12 17.4 21.8 12 21.8zM12 0C5.4 0 0 5.4 0 12c0 2.1.6 4.2 1.6 6L0 24l6.2-1.6c1.8 1 3.8 1.5 5.8 1.5 6.6 0 12-5.4 12-12S18.6 0 12 0z"/></svg>',
    ig: svg('<rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><path d="M17.5 6.5h.01"/>'),
    fb: svg('<path d="M18 2h-3a5 5 0 0 0-5 5v3H7v4h3v8h4v-8h3l1-4h-4V7a1 1 0 0 1 1-1h3z"/>'),
    tt: svg('<path d="M9 12a4 4 0 1 0 4 4V2c.5 2.5 2.5 4.5 5 5"/>'),
  };

  /* ---------- helpers ---------- */
  async function getJSON(url, cacheKey, ttlSec) {
    if (cacheKey) {
      try {
        const c = JSON.parse(sessionStorage.getItem(cacheKey) || 'null');
        if (c && Date.now() - c.t < ttlSec * 1000) return c.d;
      } catch { /* ignore */ }
    }
    const r = await fetch(url, { headers: { Accept: 'application/json' } });
    if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; }
    const d = await r.json();
    if (cacheKey) { try { sessionStorage.setItem(cacheKey, JSON.stringify({ t: Date.now(), d })); } catch { /* full */ } }
    return d;
  }

  function money(v) {
    const n = Number(v);
    if (v === null || v === undefined || v === '' || isNaN(n)) return '';
    return (S.currency_symbol || '₹') + n.toLocaleString('en-IN', { minimumFractionDigits: n % 1 ? 2 : 0, maximumFractionDigits: 2 });
  }
  const pct = (price, mrp) => (Number(mrp) > Number(price) && Number(price) > 0) ? Math.round((mrp - price) * 100 / mrp) : 0;
  const shopName = () => S.shop_name || 'Mizara Fancy Store';
  const waNumber = () => String(S.whatsapp || S.phone || '').replace(/\D/g, '');
  const waLink = text => waNumber() ? `https://wa.me/${waNumber()}?text=${enc(text)}` : '';

  function priceHtml(price, mrp) {
    const off = pct(price, mrp);
    return `<span class="now">${money(price)}</span>` +
      (off ? `<span class="mrp">${money(mrp)}</span><span class="off">${off}% off</span>` : '');
  }

  /** Highlight the search words inside text (both escaped). */
  function mark(text, q) {
    const words = String(q || '').trim().split(/\s+/).filter(w => w.length > 0).map(w => w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'));
    if (!words.length) return esc(text);
    const re = new RegExp(`(${words.join('|')})`, 'ig');
    return String(text ?? '').split(re).map((part, i) => i % 2 ? `<mark>${esc(part)}</mark>` : esc(part)).join('');
  }

  function setMeta({ title, description, canonical, robots, image }) {
    if (title) { document.title = title; setTag('meta[property="og:title"]', 'content', title); }
    if (description) { setTag('meta[name="description"]', 'content', description); setTag('meta[property="og:description"]', 'content', description); }
    if (canonical) { setTag('link[rel="canonical"]', 'href', absUrl(canonical)); setTag('meta[property="og:url"]', 'content', absUrl(canonical)); }
    if (robots) setTag('meta[name="robots"]', 'content', robots);
    if (image) setTag('meta[property="og:image"]', 'content', image);
  }
  function setTag(sel, attr, val) { const el = $(sel); if (el) el.setAttribute(attr, val); }
  function jsonLd(obj) {
    $$('script[data-ld]').forEach(s => s.remove());
    const s = document.createElement('script');
    s.type = 'application/ld+json';
    s.dataset.ld = '1';
    s.textContent = JSON.stringify(obj).replace(/</g, '\\u003c');
    document.head.appendChild(s);
  }

  let toastTimer;
  function toast(msg, linkText, href) {
    let t = $('#toast');
    if (!t) { t = document.createElement('div'); t.id = 'toast'; t.className = 'toast'; t.setAttribute('role', 'status'); document.body.appendChild(t); }
    t.innerHTML = `<span>${esc(msg)}</span>` + (linkText ? `<a href="${esc(href)}">${esc(linkText)}</a>` : '');
    t.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove('show'), 3500);
  }

  /* ---------- cart & wishlist (localStorage) ---------- */
  const store = {
    get(k) { try { const v = JSON.parse(localStorage.getItem(k) || '[]'); return Array.isArray(v) ? v : []; } catch { return []; } },
    set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* private mode */ } updateCounts(); },
  };
  const MAX_QTY = 10;
  const Cart = {
    items: () => store.get('mz_cart'),
    count() { return this.items().reduce((n, x) => n + (Number(x.q) || 0), 0); },
    add(item, qty) {
      const list = this.items();
      const ex = list.find(x => x.v === item.v);
      if (ex) Object.assign(ex, item, { q: Math.min(MAX_QTY, (Number(ex.q) || 0) + qty) });
      else list.push({ ...item, q: Math.min(MAX_QTY, qty) });
      store.set('mz_cart', list);
    },
    setQty(v, q) { const list = this.items(); const ex = list.find(x => x.v === v); if (ex) { ex.q = Math.max(1, Math.min(MAX_QTY, q)); store.set('mz_cart', list); } },
    remove(v) { store.set('mz_cart', this.items().filter(x => x.v !== v)); },
    replace(list) { store.set('mz_cart', list); },
  };
  const Wish = {
    items: () => store.get('mz_wish'),
    has(slug) { return this.items().some(x => x.slug === slug); },
    toggle(item) {
      const list = this.items();
      const on = !list.some(x => x.slug === item.slug);
      store.set('mz_wish', on ? [item, ...list].slice(0, 100) : list.filter(x => x.slug !== item.slug));
      return on;
    },
  };
  function updateCounts() {
    const c = $('#cart-count'), w = $('#wish-count');
    if (c) { const n = Cart.count(); c.textContent = n || ''; c.dataset.n = n; }
    if (w) { const n = Wish.items().length; w.textContent = n || ''; w.dataset.n = n; }
  }
  window.addEventListener('storage', updateCounts);   // other tabs

  /* ---------- product card ---------- */
  function cartSnap(p) {
    return { v: p.pr_variant, name: p.pr_name, variant: '', price: p.pr_price, mrp: p.pr_mrp, image: p.pr_image, slug: p.pr_slug };
  }
  function wishSnap(p) {
    return { slug: p.pr_slug, name: p.pr_name, image: p.pr_image, price: p.pr_price, mrp: p.pr_mrp, brand: p.pr_brand_name || '' };
  }
  function card(p) {
    const href = `/p/${enc(p.pr_slug)}`;
    const out = p.pr_in_stock !== 'Y';
    const off = out ? 0 : pct(p.pr_price, p.pr_mrp);
    const pics = p.pr_image
      ? `<img src="${imgUrl(p.pr_image)}" alt="${esc(p.pr_name)}" loading="lazy">` + (p.pr_image2 ? `<img class="img2" src="${imgUrl(p.pr_image2)}" alt="" loading="lazy">` : '')
      : `<div class="noimg"><img src="/images/icon.png" alt=""></div>`;
    const from = Number(p.pr_variant_count) > 1 && Number(p.pr_min_price) < Number(p.pr_max_price);
    let action;
    if (out) action = `<a class="btn btn-outline" href="${href}">View</a>`;
    else if (Number(p.pr_variant_count) > 1) action = `<a class="btn btn-outline" href="${href}">Choose options</a>`;
    else action = `<button type="button" class="btn btn-green" data-add="${esc(JSON.stringify(cartSnap(p)))}">Add to cart</button>`;
    // photos from open product databases (CC BY-SA) carry their credit
    const credit = p.pr_image && p.pr_image_credit ? `<span class="pic-credit">${esc(p.pr_image_credit)}</span>` : '';
    return `<div class="card${out ? ' out' : ''}">
      <a class="pic" href="${href}">${pics}${credit}</a>
      <div class="badges">${out ? '<span class="badge out">Sold out</span>' : ''}${off ? `<span class="badge off">${off}% off</span>` : ''}${p.pr_anti_tarnish_yn === 'Y' ? '<span class="badge at">Anti-tarnish</span>' : ''}${p.pr_new_arrival_yn === 'Y' ? '<span class="badge">New</span>' : ''}</div>
      <button type="button" class="heart${Wish.has(p.pr_slug) ? ' on' : ''}" data-wish="${esc(JSON.stringify(wishSnap(p)))}" aria-label="Save to wishlist">${I.heart}</button>
      <div class="info">
        ${p.pr_brand_name ? `<span class="brand">${esc(p.pr_brand_name)}</span>` : ''}
        <a class="name" href="${href}">${esc(p.pr_name)}</a>
        <div class="price">${from ? '<span class="muted" style="font-size:.8rem">from</span>' : ''}${priceHtml(from ? p.pr_min_price : p.pr_price, from ? null : p.pr_mrp)}</div>
        <div class="add">${action}</div>
      </div>
    </div>`;
  }

  // one handler for every "add to cart" / heart button on the page
  document.addEventListener('click', e => {
    const add = e.target.closest('[data-add]');
    if (add) {
      e.preventDefault();
      try { Cart.add(JSON.parse(add.dataset.add), 1); toast('Added to your cart', 'View cart', '/cart'); } catch { /* bad data */ }
      return;
    }
    const h = e.target.closest('[data-wish]');
    if (h) {
      e.preventDefault();
      try {
        const on = Wish.toggle(JSON.parse(h.dataset.wish));
        $$(`[data-wish]`).filter(x => { try { return JSON.parse(x.dataset.wish).slug === JSON.parse(h.dataset.wish).slug; } catch { return false; } })
          .forEach(x => x.classList.toggle('on', on));
        toast(on ? 'Saved to your wishlist' : 'Removed from your wishlist', on ? 'View wishlist' : '', '/wishlist');
        if (document.body.dataset.page === 'wishlist') pageWishlist();
      } catch { /* bad data */ }
    }
  });

  /* ---------- header / footer ---------- */
  const topCats = () => {
    const top = CATS.filter(c => c.cat_level === 0);
    const withProducts = top.filter(c => c.cat_product_count > 0);
    return withProducts.length ? withProducts : top;
  };
  const childCats = id => CATS.filter(c => c.cat_parent === id && (c.cat_product_count > 0 || !CATS.some(x => x.cat_product_count > 0)));

  function renderHeader() {
    const current = location.pathname.startsWith('/c/') ? decodeURIComponent(location.pathname.slice(3)) : '';
    const currentTop = (() => {
      let c = CATS.find(x => x.cat_slug === current);
      while (c && c.cat_parent) c = CATS.find(x => x.cat_id === c.cat_parent);
      return c ? c.cat_slug : '';
    })();
    const mega = topCats().map(t => {
      const kids = childCats(t.cat_id);
      const drop = kids.length ? `<div class="drop"><ul>${kids.map(k =>
        `<li><a href="/c/${enc(k.cat_slug)}">${esc(k.cat_name)}</a></li>` +
        childCats(k.cat_id).map(g => `<li><a class="lvl2" href="/c/${enc(g.cat_slug)}">${esc(g.cat_name)}</a></li>`).join('')).join('')}
        <li><a class="all" href="/c/${enc(t.cat_slug)}">View all ${esc(t.cat_name)} ›</a></li></ul></div>` : '';
      return `<li><a href="/c/${enc(t.cat_slug)}"${t.cat_slug === currentTop ? ' class="on"' : ''}>${esc(t.cat_name)}</a>${drop}</li>`;
    }).join('');
    const tree = parent => {
      const kids = parent ? childCats(parent) : topCats();
      return kids.length ? `<ul>${kids.map(k => `<li><a href="/c/${enc(k.cat_slug)}">${esc(k.cat_name)}</a>${tree(k.cat_id)}</li>`).join('')}</ul>` : '';
    };
    const q = new URLSearchParams(location.search).get('q') || '';

    $('#site-header').outerHTML = `
      ${S.announcement ? `<div class="announce">${esc(S.announcement)}</div>` : ''}
      <header class="site-header">
        <div class="container hdr">
          <button type="button" class="menu-btn" id="menu-open" aria-label="Menu">${I.menu}</button>
          <a class="logo" href="/" aria-label="${esc(shopName())} – home"><img src="/images/logo-light.png" alt="${esc(shopName())}" width="140" height="46"></a>
          <div class="search" role="search">
            <form id="search-form" action="/search" autocomplete="off">
              <input id="q" name="q" type="search" value="${esc(q)}" placeholder="Search earrings, lipstick, perfume…" aria-label="Search products" maxlength="100">
              <button type="submit" aria-label="Search">${I.search}</button>
            </form>
            <div class="suggest hidden" id="suggest"></div>
          </div>
          <nav class="hdr-icons">
            ${ME
              ? `<a href="/account" aria-label="My account" class="acct">${ME.picture ? `<img class="avatar" src="${esc(ME.picture)}" alt="" referrerpolicy="no-referrer">` : `<span class="avatar">${esc((ME.name || '?').trim().charAt(0).toUpperCase())}</span>`}<span class="lbl">${esc((ME.name || '').split(' ')[0] || 'Account')}</span></a>`
              : `<a href="/account/login?next=${enc(location.pathname + location.search)}" aria-label="Sign in">${I.user}<span class="lbl">Sign in</span></a>`}
            <a href="/wishlist" aria-label="Wishlist">${I.heart}<span class="lbl">Wishlist</span><span class="count" id="wish-count"></span></a>
            <a href="/cart" aria-label="Cart">${I.bag}<span class="lbl">Cart</span><span class="count" id="cart-count"></span></a>
          </nav>
        </div>
        <nav class="catbar" aria-label="Categories"><div class="container"><ul>
          <li class="at-link hidden"><a href="/shop?flag=tarnish"${new URLSearchParams(location.search).get('flag') === 'tarnish' ? ' class="on"' : ''}>${I.spark} Anti-Tarnish</a></li>
          ${mega}
          <li><a href="/shop?flag=new">New In</a></li>
          <li><a href="/shop?flag=sale">Offers</a></li>
        </ul></div></nav>
      </header>
      <div class="drawer" id="drawer" aria-hidden="true">
        <div class="drawer-head"><b>Shop by category</b><button type="button" id="menu-close" aria-label="Close">×</button></div>
        ${tree(null)}
        <ul><li class="at-link hidden"><a href="/shop?flag=tarnish">Anti-Tarnish Jewellery</a></li><li><a href="/shop?flag=new">New In</a></li><li><a href="/shop?flag=sale">Offers</a></li><li><a href="/wishlist">Wishlist</a></li>
            <li><a href="https://mizarafancy.com">About the store</a></li></ul>
      </div>`;

    const drawer = $('#drawer');
    const bg = document.createElement('div');
    const closeDrawer = () => { drawer.classList.remove('open'); bg.remove(); };
    $('#menu-open').addEventListener('click', () => {
      bg.className = 'drawer-bg';
      bg.onclick = closeDrawer;
      document.body.appendChild(bg);
      drawer.classList.add('open');
    });
    $('#menu-close').addEventListener('click', closeDrawer);
    initSearch();
    updateCounts();
    // the Anti-Tarnish link shows once at least one such product is online
    tarnishCount().then(n => { if (n > 0) $$('.at-link').forEach(li => li.classList.remove('hidden')); });
  }
  const tarnishCount = () => getJSON(`${API}/Store/getProducts?flag=tarnish&size=1`, 'mz_at_count', 300)
    .then(d => d?.meta?.total ?? (d?.items?.length || 0)).catch(() => 0);

  function initSearch() {
    const form = $('#search-form'), input = $('#q'), box = $('#suggest');
    let timer, seq = 0, active = -1;
    const hide = () => { box.classList.add('hidden'); active = -1; };
    form.addEventListener('submit', e => {
      const q = input.value.trim();
      if (!q) { e.preventDefault(); input.focus(); }
    });
    input.addEventListener('input', () => {
      clearTimeout(timer);
      const q = input.value.trim();
      if (q.length < 2) { hide(); return; }
      timer = setTimeout(() => load(q), 180);
    });
    input.addEventListener('focus', () => { if (box.innerHTML && input.value.trim().length >= 2) box.classList.remove('hidden'); });
    input.addEventListener('blur', () => setTimeout(hide, 180));
    input.addEventListener('keydown', e => {
      const links = $$('a', box);
      if (box.classList.contains('hidden') || !links.length) return;
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        active = (active + (e.key === 'ArrowDown' ? 1 : -1) + links.length) % links.length;
        links.forEach((a, i) => a.classList.toggle('active', i === active));
        links[active].scrollIntoView({ block: 'nearest' });
      } else if (e.key === 'Enter' && active >= 0) {
        e.preventDefault();
        location.href = links[active].href;
      } else if (e.key === 'Escape') {
        hide();
      }
    });
    async function load(q) {
      const my = ++seq;
      let d;
      try { d = await getJSON(`${API}/Store/suggest?q=${enc(q)}`); } catch { return; }
      if (my !== seq) return;   // a newer request is on its way
      let html = '';
      if (d.categories?.length) html += '<h6>Categories</h6>' + d.categories.map(c =>
        `<a href="/c/${enc(c.cat_slug)}"><span class="s-name">${mark(c.cat_name, q)}${c.cat_parent_name ? ` <span class="s-sub">in ${esc(c.cat_parent_name)}</span>` : ''}</span></a>`).join('');
      if (d.brands?.length) html += '<h6>Brands</h6>' + d.brands.map(b =>
        `<a href="/shop?brands=${enc(b.ma_slug)}"><span class="s-name">${mark(b.ma_name, q)}</span></a>`).join('');
      if (d.products?.length) html += '<h6>Products</h6>' + d.products.map(p =>
        `<a href="/p/${enc(p.pr_slug)}">${p.pr_image ? `<img src="${imgUrl(p.pr_image)}" alt="">` : '<span class="ph"></span>'}
          <span class="s-name">${mark(p.pr_name, q)}<br><span class="s-sub">${esc(p.pr_category_name || '')}</span></span>
          <span>${money(p.pr_price)}</span></a>`).join('');
      html += html
        ? `<a class="s-all" href="/search?q=${enc(q)}">See all results for “${esc(q)}”</a>`
        : `<div style="padding:1rem" class="muted">No matches for “${esc(q)}”. Try another word.</div>`;
      box.innerHTML = html;
      active = -1;
      box.classList.remove('hidden');
    }
  }

  function renderFooter() {
    const socials = [['instagram', I.ig, 'Instagram'], ['facebook', I.fb, 'Facebook'], ['tiktok', I.tt, 'TikTok']]
      .map(([k, ic, n]) => safeUrl(S[k]) ? `<a href="${esc(safeUrl(S[k]))}" target="_blank" rel="noopener" aria-label="${n}">${ic}</a>` : '').join('');
    const phone = S.phone ? `<li><a href="tel:${esc(String(S.phone).replace(/[^\d+]/g, ''))}">${esc(S.phone)}</a></li>` : '';
    const email = S.email ? `<li><a href="mailto:${esc(S.email)}">${esc(S.email)}</a></li>` : '';
    const wa = waLink(`Hi ${shopName()}, I have a question about an order.`);
    $('#site-footer').outerHTML = `
      <section class="trust"><div class="container">
        <div>${I.truck}<span><b>Delivery across India</b>Shipped with Delhivery</span></div>
        <div>${I.cash}<span><b>Cash on delivery</b>On eligible products</span></div>
        <div>${I.shield}<span><b>Secure payments</b>UPI, cards &amp; net banking via Razorpay</span></div>
        <div>${I.ret}<span><b>Easy returns</b>See each product's return period</span></div>
      </div></section>
      <footer class="site-footer"><div class="container">
        <div>
          <a class="logo" href="/"><img src="/images/logo-light.png" alt="${esc(shopName())}"></a>
          <p>${esc(S.tagline || 'Jewellery, cosmetics, perfumes and gifts.')}</p>
          <div class="socials">${socials}</div>
        </div>
        <div><h4>Shop</h4><ul>${topCats().map(c => `<li><a href="/c/${enc(c.cat_slug)}">${esc(c.cat_name)}</a></li>`).join('')}
          <li><a href="/shop?flag=new">New In</a></li><li><a href="/shop?flag=sale">Offers</a></li></ul></div>
        <div><h4>Help</h4><ul>
          <li><a href="/track">Track your order</a></li><li><a href="/account/orders">My orders</a></li><li><a href="/cart">Your cart</a></li><li><a href="/wishlist">Wishlist</a></li>
          <li><a href="https://mizarafancy.com/about.html">About us</a></li><li><a href="https://mizarafancy.com/contact.html">Contact us</a></li></ul></div>
        <div><h4>Contact</h4><ul>${phone}${email}${S.address ? `<li>${esc(S.address)}</li>` : ''}</ul></div>
        <div class="copy">© ${new Date().getFullYear()} ${esc(shopName())}. All rights reserved.</div>
      </div></footer>
      ${wa ? `<a class="wa-float" href="${esc(wa)}" target="_blank" rel="noopener" aria-label="Chat on WhatsApp">${I.wa}</a>` : ''}`;
  }

  /* ================= pages ================= */

  /* ---------- home: products first ----------
     Slim welcome strip, category chips, then the product grid with quick tabs (All / New / Offers / Trending)
     and "Show more"; brands at the end. No big banner: customers see products straight away. */
  async function pageHome() {
    setMeta({ title: S.seo_title ? `${S.seo_title} – Online Shop` : `${shopName()} – Shop Jewellery, Cosmetics & Perfumes Online`, canonical: '/' });
    const main = $('#main');
    main.innerHTML = `
      <section class="home-strip"><div class="container">
        <div><h1>${esc(shopName())}</h1>
        <p>${esc(S.tagline || 'Jewellery, cosmetics, perfumes and gifts — delivered to your door.')}</p></div>
        <ul class="home-perks"><li>${I.box}<span>Delivery across India</span></li><li>${I.cash}<span>Cash on delivery</span></li></ul>
      </div></section>
      <section class="at-band" id="h-at"><div class="container at-band-in">
        <div class="at-copy">
          <span class="at-eyebrow">${I.spark} New collection</span>
          <h2>Anti-Tarnish <em>Jewellery</em></h2>
          <p>Shine that stays — water-friendly, skin-friendly pieces made for everyday wear.</p>
          <a class="btn btn-gold hidden" id="h-at-all" href="/shop?flag=tarnish">Shop the collection</a>
        </div>
        <div class="at-rail-wrap">
          <div class="at-rail" id="h-at-rail"><div class="at-soon"><img src="/images/mark-light.png" alt=""><b>Arriving soon</b><span>Our anti-tarnish pieces are being added — check back shortly.</span></div></div>
          <div class="at-nav hidden" id="h-at-nav"><button type="button" data-dir="-1" aria-label="Previous">‹</button><button type="button" data-dir="1" aria-label="Next">›</button></div>
        </div>
      </div></section>
      <section class="container home-cats" id="h-cats"></section>
      <section class="container home-products">
        <div class="home-tabs" id="h-tabs" role="tablist"></div>
        <div class="grid" id="h-grid"></div>
        <div class="more" id="h-more"></div>
      </section>
      <section class="container section" id="h-brands"></section>`;

    // category chips (photo when the category has one)
    let cats = CATS.filter(c => c.cat_level <= 1 && c.cat_product_count > 0);
    if (!cats.length) cats = CATS.filter(c => c.cat_level === 0);
    $('#h-cats').innerHTML = cats.length ? `<div class="section-head"><h2>Shop by category</h2></div><div class="cat-tiles">${cats.slice(0, 24).map(c => `
      <a class="cat-tile" href="/c/${enc(c.cat_slug)}"><span class="ct-pic">${c.cat_image ? `<img src="${imgUrl(c.cat_image)}" alt="" loading="lazy">` : `<i>${I.gem}</i>`}</span><span class="ct-name">${esc(c.cat_name)}</span>${c.cat_product_count > 0 ? `<span class="ct-n">${Number(c.cat_product_count)} items</span>` : ''}</a>`).join('')}</div>` : '';

    // anti-tarnish showcase: product rail when products exist, otherwise "arriving soon"
    getJSON(`${API}/Store/getProducts?flag=tarnish&size=16`).then(d => {
      const list = d?.items || [];
      if (!list.length) return;
      const rail = $('#h-at-rail');
      rail.innerHTML = list.map(card).join('');
      $('#h-at-all').classList.remove('hidden');
      const nav = $('#h-at-nav');
      nav.classList.remove('hidden');
      const step = dir => rail.scrollBy({ left: dir * (rail.clientWidth * 0.8), behavior: 'smooth' });
      $$('button', nav).forEach(b => b.addEventListener('click', () => step(Number(b.dataset.dir))));
    }).catch(() => { /* keep the arriving-soon panel */ });

    // product grid with tabs; a tab shows only when it has products
    const tabs = [['All products', 'sort=new'], ['Anti-Tarnish', 'flag=tarnish'], ['New arrivals', 'flag=new'], ['Offers', 'flag=sale'], ['Trending', 'flag=featured']];
    let cur = tabs[0], page = 1, items = [], total = 0;
    async function load(append) {
      const btn = $('#h-more button');
      if (btn) btn.disabled = true;
      let d;
      try { d = await getJSON(`${API}/Store/getProducts?${cur[1]}&page=${page}&size=24`); }
      catch (e) {
        $('#h-grid').innerHTML = `<div class="empty" style="grid-column:1/-1">${I.sad}<p>Could not load products. Please check your connection.</p><button class="btn btn-outline" onclick="location.reload()">Try again</button></div>`;
        $('#h-more').innerHTML = '';
        return;
      }
      const got = d?.items || [];
      total = d?.meta?.total ?? got.length;
      items = append ? items.concat(got) : got;
      const grid = $('#h-grid');
      if (!items.length) {
        grid.innerHTML = `<div class="empty" style="grid-column:1/-1">${I.gem}<h2>Our online shop is opening soon</h2><p>We are adding our collection. Meanwhile, message us on WhatsApp to order.</p></div>`;
      } else if (append) grid.insertAdjacentHTML('beforeend', got.map(card).join(''));
      else grid.innerHTML = items.map(card).join('');
      $('#h-more').innerHTML = items.length < total
        ? `<button type="button" class="btn btn-outline">Show more (${total - items.length} left)</button>`
        : (items.length ? `<a class="btn btn-outline" href="/shop">Browse all with filters</a>` : '');
      const b = $('#h-more button');
      if (b) b.addEventListener('click', () => { page++; load(true); });
    }
    const counts = await Promise.all(tabs.slice(1).map(t => getJSON(`${API}/Store/getProducts?${t[1]}&size=1`)
      .then(d => d?.meta?.total ?? (d?.items?.length || 0)).catch(() => 0)));
    const shownTabs = [tabs[0]].concat(tabs.slice(1).filter((_, i) => counts[i] > 0));
    const tabBar = $('#h-tabs');
    tabBar.innerHTML = shownTabs.length > 1
      ? shownTabs.map((t, i) => `<button type="button" role="tab" data-t="${i}" aria-selected="${i ? 'false' : 'true'}"${i ? '' : ' class="on"'}>${t[0]}</button>`).join('')
      : `<h2>Our products</h2>`;
    $$('button', tabBar).forEach(b => b.addEventListener('click', () => {
      cur = shownTabs[Number(b.dataset.t)];
      page = 1;
      $$('button', tabBar).forEach(x => { x.classList.toggle('on', x === b); x.setAttribute('aria-selected', x === b ? 'true' : 'false'); });
      load(false);
    }));
    await load(false);

    getJSON(`${API}/Store/getBrands`, 'mz_brands', 300).then(brands => {
      const el = $('#h-brands');
      if (!brands?.length) { el.remove(); return; }
      el.innerHTML = `<div class="section-head"><h2>Shop by brand</h2></div><div class="brands-row">${brands.map(b =>
        `<a href="/shop?brands=${enc(b.ma_slug)}" title="${esc(b.ma_name)}">${b.ma_logo ? `<img src="${imgUrl(b.ma_logo)}" alt="${esc(b.ma_name)}" loading="lazy">` : esc(b.ma_name)}</a>`).join('')}</div>`;
    }).catch(() => $('#h-brands')?.remove());

    jsonLd({
      '@context': 'https://schema.org', '@type': 'WebSite', name: shopName(), url: absUrl('/'),
      potentialAction: { '@type': 'SearchAction', target: absUrl('/search?q={search_term_string}'), 'query-input': 'required name=search_term_string' },
    });
  }

  /* ---------- listing: /c/<slug>, /search?q=, /shop?flag= ---------- */
  const FILTER_KEYS = ['q', 'brands', 'values', 'min', 'max', 'stock', 'flag', 'sort'];
  const FLAG_TITLES = { featured: 'Trending now', new: 'New arrivals', sale: 'Offers', tarnish: 'Anti-Tarnish Jewellery' };
  let LS = {}, listPage = 1, listData = null, listItems = [];

  function readListState() {
    const p = new URLSearchParams(location.search);
    const st = { category: location.pathname.startsWith('/c/') ? decodeURIComponent(location.pathname.slice(3).replace(/\/+$/, '')) : '' };
    FILTER_KEYS.forEach(k => st[k] = (p.get(k) || '').trim());
    return st;
  }
  function listUrl(st) {
    const p = new URLSearchParams();
    FILTER_KEYS.forEach(k => { if (st[k]) p.set(k, st[k]); });
    const base = st.category ? `/c/${enc(st.category)}` : (st.q ? '/search' : '/shop');
    const s = p.toString();
    return base + (s ? '?' + s : '');
  }
  const csv = v => (v ? String(v).split(',').filter(x => x) : []);
  const toggleCsv = (v, item) => { const a = csv(v); return (a.includes(item) ? a.filter(x => x !== item) : [...a, item]).join(','); };

  function pageList() {
    $('#main').innerHTML = `
      <div class="container">
        <nav class="crumbs" id="crumbs" aria-label="Breadcrumb"></nav>
        <div class="list-head"><div><h1 id="l-title">Shop</h1><span class="count" id="l-count"></span></div></div>
        <p class="cat-desc hidden" id="l-desc"></p>
        <div class="subcats" id="l-subcats"></div>
        <div class="listing">
          <aside class="filters" id="filters" aria-label="Filters"></aside>
          <section>
            <div class="toolbar">
              <button type="button" class="btn btn-outline filter-btn" id="f-open">Filters</button>
              <div class="chips" id="chips"></div>
              <select id="sort" aria-label="Sort by">
                <option value="">Recommended</option><option value="new">Newest first</option>
                <option value="price_asc">Price: low to high</option><option value="price_desc">Price: high to low</option>
                <option value="name">Name A–Z</option>
              </select>
            </div>
            <div class="grid" id="grid">${'<div class="skeleton card-sk"></div>'.repeat(8)}</div>
            <div class="load-more" id="more"></div>
          </section>
        </div>
      </div>`;

    const filters = $('#filters');
    const bg = document.createElement('div');
    const closeF = () => { filters.classList.remove('open'); bg.remove(); };
    $('#f-open').addEventListener('click', () => { bg.className = 'drawer-bg'; bg.onclick = closeF; document.body.appendChild(bg); filters.classList.add('open'); });
    filters.addEventListener('click', e => {
      if (e.target.closest('#f-close')) closeF();
      if (e.target.closest('#f-price')) {
        const min = $('#f-min').value.trim(), max = $('#f-max').value.trim();
        go({ min: min && !isNaN(min) ? String(Math.max(0, Number(min))) : '', max: max && !isNaN(max) ? String(Math.max(0, Number(max))) : '' });
      }
      const more = e.target.closest('[data-more]');
      if (more) { $$(`[data-group="${more.dataset.more}"] label.hidden`).forEach(l => l.classList.remove('hidden')); more.remove(); }
    });
    filters.addEventListener('change', e => {
      const t = e.target;
      if (t.dataset.brand !== undefined) go({ brands: toggleCsv(LS.brands, t.dataset.brand) });
      else if (t.dataset.val !== undefined) go({ values: toggleCsv(LS.values, t.dataset.val) });
      else if (t.id === 'f-stock') go({ stock: t.checked ? '1' : '' });
    });
    $('#chips').addEventListener('click', e => {
      const c = e.target.closest('[data-clear]');
      if (!c) return;
      const k = c.dataset.clear, v = c.dataset.v;
      if (k === 'all') go({ q: '', brands: '', values: '', min: '', max: '', stock: '', flag: '' });
      else if (k === 'brands' || k === 'values') go({ [k]: toggleCsv(LS[k], v) });
      else if (k === 'price') go({ min: '', max: '' });
      else go({ [k]: '' });
    });
    $('#sort').addEventListener('change', e => go({ sort: e.target.value }));
    $('#more').addEventListener('click', e => { if (e.target.closest('button')) { listPage++; loadList(true); } });
    window.addEventListener('popstate', () => { LS = readListState(); listPage = 1; loadList(false); });

    function go(changes) {
      LS = { ...LS, ...changes };
      history.pushState(null, '', listUrl(LS));
      listPage = 1;
      closeF();
      loadList(false);
    }

    LS = readListState();
    loadList(false);
  }

  async function loadList(append) {
    const p = new URLSearchParams();
    if (LS.category) p.set('category', LS.category);
    FILTER_KEYS.forEach(k => { if (LS[k]) p.set(k, LS[k]); });
    p.set('page', listPage);
    p.set('size', 24);
    const btn = $('#more button');
    if (btn) btn.disabled = true;
    let d;
    try {
      d = await getJSON(`${API}/Store/getProducts?${p}`);
    } catch (e) {
      $('#grid').innerHTML = `<div class="empty" style="grid-column:1/-1">${I.sad}<p>Could not load products. ${e.status === 429 ? 'Please wait a moment.' : 'Please check your connection.'}</p><button class="btn btn-outline" onclick="location.reload()">Try again</button></div>`;
      return;
    }
    listData = d;
    listItems = append ? listItems.concat(d.items) : d.items;
    renderList(append);
  }

  function renderList(append) {
    const d = listData, m = d.meta || {}, st = LS;
    const cat = m.cat_id ? m : null;
    $('#sort').value = st.sort || '';

    // title + SEO
    let title = 'All products';
    if (cat) title = cat.cat_name;
    else if (st.category) title = 'Category not found';
    else if (st.q) title = `Results for “${st.q}”`;
    else if (st.flag && FLAG_TITLES[st.flag]) title = FLAG_TITLES[st.flag];
    $('#l-title').textContent = title;
    $('#l-count').textContent = m.total != null ? `${m.total} ${m.total === 1 ? 'product' : 'products'}` : '';
    const desc = $('#l-desc');
    if (cat?.cat_description) { desc.textContent = cat.cat_description; desc.classList.remove('hidden'); } else desc.classList.add('hidden');
    const filtered = !!(st.q || st.brands || st.values || st.min || st.max || st.stock || st.sort);
    setMeta({
      title: (cat?.cat_seo_title || title) + ' – ' + shopName(),
      description: cat?.cat_seo_description || cat?.cat_description || `Shop ${title.toLowerCase()} online at ${shopName()}. Cash on delivery and delivery across India.`,
      canonical: st.category ? `/c/${enc(st.category)}` : (st.flag ? `/shop?flag=${enc(st.flag)}` : '/shop'),
      robots: filtered || (st.category && !cat) ? 'noindex, follow' : 'index, follow',
    });

    // breadcrumb
    const bc = [{ name: 'Home', url: '/' }, { name: 'Shop', url: '/shop' }].concat((d.breadcrumb || []).map(b => ({ name: b.cat_name, url: `/c/${enc(b.cat_slug)}` })));
    $('#crumbs').innerHTML = bc.map((b, i) => i < bc.length - 1 ? `<a href="${b.url}">${esc(b.name)}</a><span class="sep">/</span>` : `<span>${esc(b.name)}</span>`).join('');
    if (bc.length > 2) jsonLd({ '@context': 'https://schema.org', '@type': 'BreadcrumbList', itemListElement: bc.map((b, i) => ({ '@type': 'ListItem', position: i + 1, name: b.name, item: absUrl(b.url) })) });

    // drill-down chips under the title
    const keepQ = st.q ? `?q=${enc(st.q)}` : '';
    const subs = (d.categories || []).filter(c => c.cat_product_count > 0 || c.is_current === 'Y');
    $('#l-subcats').innerHTML = subs.length > 0 && (cat || !st.q) ? subs.map(c =>
      `<a href="/c/${enc(c.cat_slug)}${keepQ}"${c.is_current === 'Y' ? ' class="on"' : ''}>${esc(c.cat_name)}<small>(${c.cat_product_count})</small></a>`).join('') : '';

    // grid
    const grid = $('#grid');
    if (!listItems.length) {
      grid.innerHTML = `<div class="empty" style="grid-column:1/-1">${I.box}<h2>No products found</h2>
        <p>${filtered ? 'Try removing a filter or searching for something else.' : 'New stock is on its way — please check back soon.'}</p>
        ${filtered ? '<a class="btn btn-outline" href="' + (st.category ? `/c/${enc(st.category)}` : '/shop') + '">Clear filters</a>' : '<a class="btn btn-outline" href="/shop">See all products</a>'}</div>`;
    } else if (append) {
      grid.insertAdjacentHTML('beforeend', d.items.map(card).join(''));
    } else {
      grid.innerHTML = listItems.map(card).join('');
    }
    $('#more').innerHTML = listItems.length < (m.total || 0)
      ? `<button type="button" class="btn btn-outline">Show more (${m.total - listItems.length} left)</button>` : '';

    if (!append) renderFilters();
  }

  function renderFilters() {
    const d = listData, m = d.meta || {}, st = LS;
    const brands = csv(st.brands), vals = csv(st.values);
    const keepQ = st.q ? `?q=${enc(st.q)}` : '';
    let html = `<div class="f-head"><b>Filters</b><button type="button" id="f-close" aria-label="Close">×</button></div>`;

    // categories (drill-down)
    const crumbs = d.breadcrumb || [];
    const cats = (d.categories || []).filter(c => c.cat_product_count > 0 || c.is_current === 'Y');
    if (cats.length || crumbs.length) {
      const up = crumbs.length > 1 ? crumbs[crumbs.length - 2] : null;
      html += `<div class="fgroup fcats"><b>Category</b>
        ${crumbs.length ? `<a class="up" href="${up ? `/c/${enc(up.cat_slug)}` : '/shop'}${keepQ}">‹ ${up ? esc(up.cat_name) : 'All categories'}</a>` : ''}
        ${cats.map(c => `<a href="/c/${enc(c.cat_slug)}${keepQ}"${c.is_current === 'Y' ? ' class="on"' : ''}>${esc(c.cat_name)}<small>${c.cat_product_count}</small></a>`).join('')}</div>`;
    }
    // price
    if (m.price_min != null) {
      html += `<div class="fgroup"><b>Price</b><div class="price-range">
        <input id="f-min" type="number" min="0" inputmode="numeric" placeholder="${Math.floor(m.price_min)}" value="${esc(st.min)}" aria-label="Minimum price">
        <span>–</span>
        <input id="f-max" type="number" min="0" inputmode="numeric" placeholder="${Math.ceil(m.price_max)}" value="${esc(st.max)}" aria-label="Maximum price">
        <button type="button" id="f-price" aria-label="Apply price">Go</button></div></div>`;
    }
    // brands
    const list = (key, items, render) => {
      const LIMIT = 8;
      return items.map((x, i) => render(x, i >= LIMIT && !x.checked)).join('') +
        (items.length > LIMIT && items.slice(LIMIT).some(x => !x.checked) ? `<button type="button" class="more" data-more="${key}">+ ${items.length - LIMIT} more</button>` : '');
    };
    if (d.brands?.length) {
      const items = d.brands.map(b => ({ ...b, checked: brands.includes(b.slug) }));
      html += `<div class="fgroup" data-group="brand"><b>Brand</b>${list('brand', items, (b, hide) =>
        `<label${hide ? ' class="hidden"' : ''}><input type="checkbox" data-brand="${esc(b.slug)}"${b.checked ? ' checked' : ''}> ${esc(b.name)}<small>${b.cnt}</small></label>`)}</div>`;
    }
    // attributes
    const groups = [];
    (d.facets || []).forEach(f => {
      let g = groups.find(x => x.at_id === f.at_id);
      if (!g) groups.push(g = { at_id: f.at_id, at_name: f.at_name, at_type: f.at_type, values: [] });
      g.values.push({ ...f, checked: vals.includes(String(f.av_id)) });
    });
    groups.forEach(g => {
      html += `<div class="fgroup" data-group="at${g.at_id}"><b>${esc(g.at_name)}</b>${list('at' + g.at_id, g.values, (v, hide) =>
        `<label${hide ? ' class="hidden"' : ''}><input type="checkbox" data-val="${v.av_id}"${v.checked ? ' checked' : ''}>
          ${g.at_type === 'color' && v.av_color ? `<span class="sw" style="background:${esc(/^#[0-9a-f]{3,6}$/i.test(v.av_color) ? v.av_color : '#ccc')}"></span>` : ''}
          ${esc(v.av_value)}<small>${v.cnt}</small></label>`)}</div>`;
    });
    html += `<div class="fgroup"><label><input type="checkbox" id="f-stock"${st.stock === '1' ? ' checked' : ''}> In stock only</label></div>`;
    $('#filters').innerHTML = html;

    // active filter chips
    const chips = [];
    if (st.q) chips.push(`<button type="button" class="chip" data-clear="q"><b>Search:</b> ${esc(st.q)} ×</button>`);
    if (st.flag && FLAG_TITLES[st.flag]) chips.push(`<button type="button" class="chip" data-clear="flag">${FLAG_TITLES[st.flag]} ×</button>`);
    brands.forEach(b => chips.push(`<button type="button" class="chip" data-clear="brands" data-v="${esc(b)}">${esc(d.brands?.find(x => x.slug === b)?.name || b)} ×</button>`));
    vals.forEach(v => {
      const f = (d.facets || []).find(x => String(x.av_id) === v);
      chips.push(`<button type="button" class="chip" data-clear="values" data-v="${esc(v)}">${f ? `<b>${esc(f.at_name)}:</b> ${esc(f.av_value)}` : 'Filter'} ×</button>`);
    });
    if (st.min || st.max) chips.push(`<button type="button" class="chip" data-clear="price">${st.min ? money(st.min) : money(0)} – ${st.max ? money(st.max) : 'any'} ×</button>`);
    if (st.stock) chips.push(`<button type="button" class="chip" data-clear="stock">In stock ×</button>`);
    if (chips.length > 1) chips.push(`<button type="button" class="chip clear" data-clear="all">Clear all</button>`);
    $('#chips').innerHTML = chips.join('');
  }

  /* ---------- product page: /p/<slug> ---------- */
  async function pageProduct() {
    const slug = decodeURIComponent(location.pathname.replace(/^\/p\//, '').replace(/\/+$/, ''));
    let d;
    try {
      d = await getJSON(`${API}/Store/getProduct?slug=${enc(slug)}`);
    } catch (e) {
      setMeta({ title: 'Product not found – ' + shopName(), robots: 'noindex, follow' });
      $('#main').innerHTML = `<div class="container notfound">${I.sad}<h1>${e.status === 404 ? 'This product is not available' : 'Could not load this product'}</h1>
        <p class="muted">${e.status === 404 ? 'It may have sold out or been removed.' : 'Please check your connection and try again.'}</p>
        <a class="btn btn-green" href="/shop">Continue shopping</a></div>`;
      return;
    }
    const p = d.product;
    const variants = d.variants.map(v => {
      const attrs = {};
      try { JSON.parse(v.pv_attrs || '[]').forEach(a => attrs[a.at] = a.av); } catch { /* none */ }
      return { ...v, attrs };
    });
    const options = [];
    d.options.forEach(o => {
      let g = options.find(x => x.at_id === o.at_id);
      if (!g) options.push(g = { at_id: o.at_id, at_name: o.at_name, at_type: o.at_type, values: [] });
      g.values.push(o);
    });

    // start with the variant shown on cards (in stock / default), or ?v=<pv_id>
    const want = Number(new URLSearchParams(location.search).get('v'));
    let cur = variants.find(v => v.pv_id === want) || variants.find(v => v.pv_id === p.pr_variant) || variants[0];
    let sel = { ...cur.attrs };
    let qty = 1;

    const matches = (v, s) => options.every(o => s[o.at_id] == null || v.attrs[o.at_id] === s[o.at_id]);
    const find = s => variants.find(v => options.every(o => v.attrs[o.at_id] === s[o.at_id]));
    const bc = [{ name: 'Home', url: '/' }, { name: 'Shop', url: '/shop' }]
      .concat(d.breadcrumb.map(b => ({ name: b.cat_name, url: `/c/${enc(b.cat_slug)}` })))
      .concat([{ name: p.pr_name, url: `/p/${enc(p.pr_slug)}` }]);

    $('#main').innerHTML = `
      <div class="container">
        <nav class="crumbs" aria-label="Breadcrumb">${bc.map((b, i) => i < bc.length - 1 ? `<a href="${b.url}">${esc(b.name)}</a><span class="sep">/</span>` : `<span>${esc(b.name)}</span>`).join('')}</nav>
        <div class="pdp">
          <div class="gallery" id="gallery"></div>
          <div class="pinfo">
            ${p.pr_brand_name ? `<a class="brand" href="/shop?brands=${enc(p.pr_brand_slug)}">${esc(p.pr_brand_name)}</a>` : ''}
            <h1>${esc(p.pr_name)}</h1>
            ${p.pr_anti_tarnish_yn === 'Y' ? `<a class="at-tag" href="/shop?flag=tarnish">${I.spark}<span><b>Anti-tarnish</b> · keeps its shine, made for everyday wear</span></a>` : ''}
            ${p.pr_short_desc ? `<p class="short">${esc(p.pr_short_desc)}</p>` : ''}
            <div class="price" id="p-price"></div>
            <div class="tax">Inclusive of all taxes</div>
            <div id="p-options"></div>
            <div class="stock-note" id="p-stock"></div>
            <div class="buy">
              <div class="qty"><button type="button" id="q-minus" aria-label="Less">−</button><input id="q-val" type="number" value="1" min="1" max="${MAX_QTY}" aria-label="Quantity"><button type="button" id="q-plus" aria-label="More">+</button></div>
              <button type="button" class="btn btn-green" id="p-add">Add to cart</button>
              <button type="button" class="btn btn-gold" id="p-buy">Buy now</button>
              <button type="button" class="btn heart-btn${Wish.has(p.pr_slug) ? ' on' : ''}" data-wish="${esc(JSON.stringify(wishSnap(p)))}" aria-label="Save to wishlist">${I.heart}</button>
            </div>
            <ul class="perks">
              <li>${I.truck}<span>Delivery across India</span></li>
              ${p.pr_cod_yn === 'Y' ? `<li>${I.cash}<span>Cash on delivery available</span></li>` : `<li>${I.cash}<span>Prepaid orders only for this item</span></li>`}
              <li>${I.ret}<span>${Number(p.pr_return_days) > 0 ? `Easy ${p.pr_return_days}-day returns` : 'This item cannot be returned'}</span></li>
              <li>${I.shield}<span>Secure payment by UPI, cards &amp; net banking</span></li>
            </ul>
            <a class="ask-wa hidden" id="p-wa" target="_blank" rel="noopener">${I.wa} Ask about this product on WhatsApp</a>
          </div>
        </div>
        <div class="pdetails">
          <div class="desc"><h3>Description</h3>${(p.pr_description || p.pr_short_desc || 'More details coming soon.').split(/\n\s*\n/).map(t => `<p>${esc(t).replace(/\n/g, '<br>')}</p>`).join('')}</div>
          <div><h3>Specifications</h3><table class="specs" id="p-specs"></table></div>
        </div>
        ${d.related.length ? `<section class="section"><div class="section-head"><h2>You may also like</h2>${d.breadcrumb.length ? `<a href="/c/${enc(d.breadcrumb[d.breadcrumb.length - 1].cat_slug)}">View all ›</a>` : ''}</div>
          <div class="row-scroll">${d.related.map(card).join('')}</div></section>` : ''}
      </div>`;

    // gallery
    let galleryFiles = [];
    function renderGallery() {
      const mine = d.images.filter(i => i.pi_variant === cur.pv_id);
      const common = d.images.filter(i => !i.pi_variant);
      const others = d.images.filter(i => i.pi_variant && i.pi_variant !== cur.pv_id);
      const list = [...mine, ...common, ...(mine.length || common.length ? [] : others)];
      const files = list.map(i => i.pi_file);
      if (files.join() === galleryFiles.join() && $('#gallery').innerHTML) return;
      galleryFiles = files;
      const g = $('#gallery');
      if (!list.length) { g.className = 'gallery single'; g.innerHTML = `<div class="main"><div class="noimg" style="height:100%;display:flex;align-items:center;justify-content:center"><img src="/images/icon.png" alt="" style="width:30%;opacity:.3"></div></div>`; return; }
      g.className = 'gallery' + (list.length === 1 ? ' single' : '');
      g.innerHTML = (list.length > 1 ? `<div class="thumbs">${list.map((im, i) => `<button type="button"${i ? '' : ' class="on"'} data-i="${i}" aria-label="Photo ${i + 1}"><img src="${imgUrl(im.pi_file)}" alt="" loading="lazy"></button>`).join('')}</div>` : '') +
        `<div class="main" id="g-main"><img src="${imgUrl(list[0].pi_file)}" alt="${esc(list[0].pi_alt || p.pr_name)}"></div>` +
        `<p class="g-credit" id="g-credit">${esc(list[0].pi_credit || '')}</p>`;
      $$('.thumbs button', g).forEach(b => b.addEventListener('click', () => {
        const im = list[Number(b.dataset.i)];
        const main = $('#g-main img');
        main.src = imgUrl(im.pi_file);
        main.alt = im.pi_alt || p.pr_name;
        $('#g-credit').textContent = im.pi_credit || '';
        $('.thumbs button', g).forEach(x => x.classList.toggle('on', x === b));
      }));
      const main = $('#g-main');
      main.addEventListener('click', () => main.classList.toggle('zoom'));
      main.addEventListener('mousemove', e => {
        if (!main.classList.contains('zoom')) return;
        const r = main.getBoundingClientRect();
        $('img', main).style.transformOrigin = `${((e.clientX - r.left) / r.width) * 100}% ${((e.clientY - r.top) / r.height) * 100}%`;
      });
      main.addEventListener('mouseleave', () => main.classList.remove('zoom'));
    }

    function renderOptions() {
      $('#p-options').innerHTML = options.map(o => {
        const chosen = o.values.find(v => v.av_id === sel[o.at_id]);
        return `<div class="opt"><b>${esc(o.at_name)}: <span>${esc(chosen?.av_value || 'choose')}</span></b><div class="vals">${o.values.map(v => {
          const s = { ...sel, [o.at_id]: v.av_id };
          const ok = variants.some(x => matches(x, s) && x.pv_in_stock === 'Y');
          const on = sel[o.at_id] === v.av_id;
          if (o.at_type === 'color' && v.av_color && /^#[0-9a-f]{3,6}$/i.test(v.av_color))
            return `<button type="button" class="val color${on ? ' on' : ''}${ok ? '' : ' na'}" style="background:${v.av_color}" data-at="${o.at_id}" data-av="${v.av_id}" title="${esc(v.av_value)}${ok ? '' : ' (sold out)'}" aria-label="${esc(v.av_value)}"></button>`;
          return `<button type="button" class="val${on ? ' on' : ''}${ok ? '' : ' na'}" data-at="${o.at_id}" data-av="${v.av_id}"${ok ? '' : ' title="Sold out"'}>${esc(v.av_value)}</button>`;
        }).join('')}</div></div>`;
      }).join('');
    }

    function renderState() {
      cur = find(sel) || cur;
      const exact = !!find(sel);
      $('#p-price').innerHTML = priceHtml(cur.pv_price, cur.pv_mrp);
      const stockEl = $('#p-stock');
      const buyable = exact && cur.pv_in_stock === 'Y';
      if (!exact) { stockEl.className = 'stock-note out'; stockEl.textContent = 'This combination is not available'; }
      else if (cur.pv_in_stock !== 'Y') { stockEl.className = 'stock-note out'; stockEl.textContent = 'Sold out'; }
      else if (cur.pv_few_left) { stockEl.className = 'stock-note low'; stockEl.textContent = `Hurry — only ${cur.pv_few_left} left`; }
      else { stockEl.className = 'stock-note in'; stockEl.textContent = 'In stock'; }
      const maxQ = cur.pv_few_left ? Math.min(MAX_QTY, cur.pv_few_left) : MAX_QTY;
      qty = Math.max(1, Math.min(qty, maxQ));
      $('#q-val').value = qty;
      $('#q-val').max = maxQ;
      $('#p-add').disabled = $('#p-buy').disabled = !buyable;
      const specRows = [];
      if (p.pr_brand_name) specRows.push(['Brand', p.pr_brand_name]);
      if (d.breadcrumb.length) specRows.push(['Category', d.breadcrumb.map(b => b.cat_name).join(' › ')]);
      d.specs.forEach(s => specRows.push([s.at_name, s.spec_values]));
      if (cur.pv_name) specRows.push(['Variant', cur.pv_name]);
      specRows.push(['SKU', cur.pv_sku]);
      $('#p-specs').innerHTML = specRows.map(([k, v]) => `<tr><th>${esc(k)}</th><td>${esc(v)}</td></tr>`).join('');
      const wa = waLink(`Hi ${shopName()}, I am interested in "${p.pr_name}"${cur.pv_name ? ` (${cur.pv_name})` : ''}: ${absUrl(`/p/${enc(p.pr_slug)}`)}`);
      const waEl = $('#p-wa');
      if (wa) { waEl.href = wa; waEl.classList.remove('hidden'); }
      renderOptions();
      renderGallery();
    }

    $('#p-options').addEventListener('click', e => {
      const b = e.target.closest('.val');
      if (!b) return;
      const at = Number(b.dataset.at), av = Number(b.dataset.av);
      const s = { ...sel, [at]: av };
      if (!find(s)) {
        // no such combination: jump to the best variant with this value (in stock first)
        const best = variants.filter(v => v.attrs[at] === av).sort((a, b2) => (a.pv_in_stock === 'Y' ? 0 : 1) - (b2.pv_in_stock === 'Y' ? 0 : 1))[0];
        if (best) { sel = { ...best.attrs }; renderState(); return; }
      }
      sel = s;
      renderState();
    });
    $('#q-minus').addEventListener('click', () => { qty = Math.max(1, qty - 1); $('#q-val').value = qty; });
    $('#q-plus').addEventListener('click', () => { qty = Math.min(Number($('#q-val').max) || MAX_QTY, qty + 1); $('#q-val').value = qty; });
    $('#q-val').addEventListener('change', e => { qty = Math.max(1, Math.min(Number(e.target.max) || MAX_QTY, parseInt(e.target.value, 10) || 1)); e.target.value = qty; });
    const addCur = () => {
      const img = (d.images.find(i => i.pi_variant === cur.pv_id) || d.images[0])?.pi_file || null;
      Cart.add({ v: cur.pv_id, name: p.pr_name, variant: cur.pv_name || '', price: cur.pv_price, mrp: cur.pv_mrp, image: img, slug: p.pr_slug }, qty);
    };
    $('#p-add').addEventListener('click', () => { addCur(); toast('Added to your cart', 'View cart', '/cart'); });
    $('#p-buy').addEventListener('click', () => { addCur(); location.href = '/cart'; });

    renderState();

    // SEO
    const images = d.images.map(i => absUrl(imgUrl(i.pi_file)));
    setMeta({
      title: `${p.pr_seo_title || p.pr_name} – ${shopName()}`,
      description: p.pr_seo_description || p.pr_short_desc || `Buy ${p.pr_name} online at ${shopName()}. ${money(p.pr_price)}. Delivery across India.`,
      canonical: `/p/${enc(p.pr_slug)}`,
      robots: 'index, follow',
      image: images[0],
    });
    jsonLd({
      '@context': 'https://schema.org',
      '@graph': [
        {
          '@type': 'Product', name: p.pr_name, image: images, sku: p.pr_code,
          description: p.pr_short_desc || (p.pr_description || '').slice(0, 300) || p.pr_name,
          ...(p.pr_brand_name ? { brand: { '@type': 'Brand', name: p.pr_brand_name } } : {}),
          offers: variants.map(v => ({
            '@type': 'Offer', sku: v.pv_sku, price: Number(v.pv_price).toFixed(2), priceCurrency: S.currency_code || 'INR',
            availability: v.pv_in_stock === 'Y' ? 'https://schema.org/InStock' : 'https://schema.org/OutOfStock',
            url: absUrl(`/p/${enc(p.pr_slug)}?v=${v.pv_id}`), itemCondition: 'https://schema.org/NewCondition',
          })),
        },
        { '@type': 'BreadcrumbList', itemListElement: bc.map((b, i) => ({ '@type': 'ListItem', position: i + 1, name: b.name, item: absUrl(b.url) })) },
      ],
    });
  }

  /* ---------- cart ---------- */
  async function pageCart() {
    setMeta({ title: 'Your cart – ' + shopName(), robots: 'noindex, follow' });
    const main = $('#main');
    let items = Cart.items();
    if (!items.length) {
      main.innerHTML = `<div class="container"><div class="empty">${I.bag}<h1>Your cart is empty</h1><p>Find something you love.</p><a class="btn btn-green" href="/shop">Start shopping</a></div></div>`;
      return;
    }
    main.innerHTML = `<div class="container"><h1 class="page-title">Your cart</h1><div class="cart"><div class="cart-lines" id="lines">${'<div class="skeleton" style="height:110px;margin:1rem 0"></div>'.repeat(Math.min(items.length, 3))}</div><aside class="summary" id="summary"></aside></div></div>`;

    // fresh prices / availability from the server
    let live = {};
    try {
      const r = await fetch(`${API}/Store/getCart`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ variants: items.map(x => x.v) }) });
      if (r.ok) (await r.json()).forEach(x => live[x.pv_id] = x);
    } catch { live = null; }
    if (live) {
      items = items.map(x => {
        const l = live[x.v];
        if (!l) return { ...x, na: 'This item is no longer available' };
        const upd = { ...x, name: l.pr_name, variant: l.pv_name || '', price: l.pv_price, mrp: l.pv_mrp, image: l.image || x.image, slug: l.pr_slug, cod: l.pr_cod_yn };
        if (l.available !== 'Y') upd.na = 'Sold out';
        else if (x.q > l.max_qty) { upd.q = l.max_qty; upd.note = `Only ${l.max_qty} available — quantity reduced`; }
        upd.max = l.max_qty;
        return upd;
      });
      Cart.replace(items.map(({ na, note, max, cod, ...keep }) => keep));
    }
    renderCart(items);
  }

  function renderCart(items) {
    const ok = items.filter(x => !x.na);
    const sub = ok.reduce((s, x) => s + x.price * x.q, 0);
    const mrp = ok.reduce((s, x) => s + (Number(x.mrp) > Number(x.price) ? x.mrp : x.price) * x.q, 0);
    const count = ok.reduce((n, x) => n + x.q, 0);
    $('#lines').innerHTML = items.map(x => `
      <div class="line${x.na ? ' na' : ''}" data-v="${x.v}">
        <a class="pic" href="/p/${enc(x.slug)}">${x.image ? `<img src="${imgUrl(x.image)}" alt="">` : ''}</a>
        <div>
          <a class="nm" href="/p/${enc(x.slug)}?v=${x.v}">${esc(x.name)}</a>
          ${x.variant ? `<div class="vr">${esc(x.variant)}</div>` : ''}
          <div class="price" style="margin-top:.2rem">${priceHtml(x.price, x.mrp)}</div>
          ${x.na ? `<div class="warn">${esc(x.na)}</div>` : ''}${x.note ? `<div class="warn">${esc(x.note)}</div>` : ''}
          <div class="acts">
            ${x.na ? '' : `<div class="qty"><button type="button" data-q="-1" aria-label="Less">−</button><input type="number" value="${x.q}" readonly aria-label="Quantity"><button type="button" data-q="1" aria-label="More"${x.q >= (x.max || MAX_QTY) ? ' disabled' : ''}>+</button></div>`}
            <button type="button" class="rm" data-rm>Remove</button>
          </div>
        </div>
        <div class="tot">${x.na ? '' : money(x.price * x.q)}${!x.na && Number(x.mrp) > Number(x.price) ? `<small>${money(x.mrp * x.q)}</small>` : ''}</div>
      </div>`).join('');

    const lines = ok.map(x => `• ${x.name}${x.variant ? ` (${x.variant})` : ''} × ${x.q} = ${money(x.price * x.q)}`).join('\n');
    const wa = waLink(`Hi ${shopName()}, I would like to order:\n${lines}\nTotal: ${money(sub)}`);
    $('#summary').innerHTML = `
      <h3>Order summary</h3>
      <div class="r"><span>Items (${count})</span><span>${money(mrp)}</span></div>
      ${mrp > sub ? `<div class="r save"><span>Discount</span><span>− ${money(mrp - sub)}</span></div>` : ''}
      <div class="r"><span>Delivery</span><span class="muted">At checkout</span></div>
      <div class="r total"><span>Total</span><span>${money(sub)}</span></div>
      <button type="button" class="btn btn-green btn-block" id="checkout"${ok.length ? '' : ' disabled'}>Proceed to checkout</button>
      ${wa && ok.length ? `<a class="btn btn-wa btn-block" href="${esc(wa)}" target="_blank" rel="noopener">${I.wa} Order on WhatsApp</a>` : ''}
      <p class="note">Prices include GST. Pay online with UPI, cards or net banking, or cash on delivery on eligible items.</p>`;

    $('#lines').onclick = e => {
      const line = e.target.closest('.line');
      if (!line) return;
      const v = Number(line.dataset.v);
      const x = items.find(i => i.v === v);
      if (e.target.closest('[data-rm]')) {
        Cart.remove(v);
        items = items.filter(i => i.v !== v);
        if (!items.length) { pageCart(); return; }
        renderCart(items);
      }
      const q = e.target.closest('[data-q]');
      if (q && x) {
        x.q = Math.max(1, Math.min(x.max || MAX_QTY, x.q + Number(q.dataset.q)));
        delete x.note;
        Cart.setQty(v, x.q);
        renderCart(items);
      }
    };
    $('#checkout').onclick = () => {
      location.href = ME ? '/checkout' : '/account/login?next=/checkout';
    };
  }

  /* ---------- wishlist ---------- */
  function pageWishlist() {
    setMeta({ title: 'Wishlist – ' + shopName(), robots: 'noindex, follow' });
    const items = Wish.items();
    $('#main').innerHTML = `<div class="container"><h1 class="page-title">Wishlist</h1>${items.length
      ? `<div class="grid" style="padding-bottom:3rem">${items.map(w => card({
        pr_slug: w.slug, pr_name: w.name, pr_image: w.image, pr_price: w.price, pr_mrp: w.mrp, pr_brand_name: w.brand,
        pr_in_stock: 'Y', pr_variant_count: 2, pr_min_price: w.price, pr_max_price: w.price,
      }).replace('Choose options', 'View')).join('')}</div>`
      : `<div class="empty">${I.heart}<h2>No saved items yet</h2><p>Tap the heart on any product to save it here.</p><a class="btn btn-green" href="/shop">Start shopping</a></div>`}</div>`;
  }

  /* ---------- account: /account/login, /account/register, /account, /account/addresses ---------- */
  const ACC = `${API}/Store/account`;
  const STATES = ['Andaman and Nicobar Islands', 'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chandigarh', 'Chhattisgarh',
    'Dadra and Nagar Haveli and Daman and Diu', 'Delhi', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jammu and Kashmir', 'Jharkhand',
    'Karnataka', 'Kerala', 'Ladakh', 'Lakshadweep', 'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha',
    'Puducherry', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura', 'Uttar Pradesh', 'Uttarakhand', 'West Bengal'];

  async function postJSON(url, body) {
    const r = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify(body || {}) });
    if (r.status === 401) { location.href = '/account/login?next=' + enc(location.pathname); throw new Error('signed out'); }
    if (r.status === 429) return { ok: false, message: 'Too many attempts. Please wait a minute and try again.' };
    if (!r.ok) return { ok: false, message: 'Something went wrong. Please try again.' };
    return r.json();
  }
  /** Only same-site paths are allowed as "next" (no open redirect). */
  const nextUrl = () => {
    const n = new URLSearchParams(location.search).get('next') || '';
    return /^\/(?!\/)[^\s\\]*$/.test(n) && !n.startsWith('/account/login') && !n.startsWith('/account/register') ? n : '/account';
  };
  const formData = form => Object.fromEntries(new FormData(form).entries());
  function formMsg(form, msg, ok) {
    const el = $('.form-msg', form);
    if (el) { el.textContent = msg || ''; el.className = 'form-msg' + (msg ? (ok ? ' ok' : ' err') : ''); }
  }
  function busy(form, on) { $$('button[type=submit]', form).forEach(b => { b.disabled = on; b.classList.toggle('loading', on); }); }
  const eye = `<button type="button" class="pw-eye" aria-label="Show password">${svg('<path d="M1 12s4-7 11-7 11 7 11 7-4 7-11 7S1 12 1 12z"/><circle cx="12" cy="12" r="3"/>')}</button>`;
  document.addEventListener('click', e => {
    const b = e.target.closest('.pw-eye');
    if (!b) return;
    const inp = b.parentElement.querySelector('input');
    inp.type = inp.type === 'password' ? 'text' : 'password';
  });

  async function pageAccount() {
    const path = location.pathname.replace(/\/+$/, '');
    if (path === '/account/login' || path === '/account/register') {
      if (ME) { location.replace(nextUrl()); return; }
      return renderSignIn(path.endsWith('register') ? 'register' : 'login');
    }
    if (!ME) { location.replace('/account/login?next=' + enc(location.pathname)); return; }
    const om = path.match(/^\/account\/orders\/(MZ\d{8})$/i);
    if (om) return renderAccount('order:' + om[1].toUpperCase());
    return renderAccount(path === '/account/addresses' ? 'addresses' : path === '/account/orders' ? 'orders' : 'profile');
  }

  /* --- sign in / create account --- */
  async function renderSignIn(mode) {
    setMeta({ title: (mode === 'login' ? 'Sign in' : 'Create account') + ' – ' + shopName(), robots: 'noindex, follow', canonical: '/account/' + mode });
    const next = nextUrl();
    const q = next !== '/account' ? `?next=${enc(next)}` : '';
    $('#main').innerHTML = `
      <div class="container auth-wrap">
        <div class="auth-card">
          <div class="auth-tabs">
            <a href="/account/login${q}"${mode === 'login' ? ' class="on"' : ''}>Sign in</a>
            <a href="/account/register${q}"${mode === 'register' ? ' class="on"' : ''}>Create account</a>
          </div>
          <div id="g-wrap" class="hidden"><div id="g-btn"></div><div class="or"><span>or</span></div></div>
          ${mode === 'login' ? `
          <form id="f-login" novalidate>
            <label>Username or email<input name="login" autocomplete="username" required maxlength="150" autofocus></label>
            <label>Password<span class="pw">${'<input name="password" type="password" autocomplete="current-password" required maxlength="100">'}${eye}</span></label>
            <div class="form-msg" role="alert"></div>
            <button type="submit" class="btn btn-green btn-block">Sign in</button>
            <p class="muted small">New here? <a class="link" href="/account/register${q}">Create an account</a></p>
          </form>` : `
          <form id="f-register" novalidate>
            <label>Full name *<input name="name" autocomplete="name" required maxlength="100" autofocus></label>
            <div class="two">
              <label>Username<input name="username" autocomplete="username" maxlength="30" pattern="[a-zA-Z0-9._]{3,30}" placeholder="e.g. ayesha_k"></label>
              <label>Mobile number<input name="phone" type="tel" autocomplete="tel" maxlength="20" placeholder="10-digit mobile"></label>
            </div>
            <label>Email<input name="email" type="email" autocomplete="email" maxlength="150"></label>
            <p class="hint">Enter a username, an email, or both — you can sign in with either.</p>
            <label>Password *<span class="pw"><input name="password" type="password" autocomplete="new-password" required minlength="8" maxlength="100">${eye}</span></label>
            <p class="hint">At least 8 characters, with a number or symbol.</p>
            <div class="form-msg" role="alert"></div>
            <button type="submit" class="btn btn-green btn-block">Create account</button>
            <p class="muted small">Already have an account? <a class="link" href="/account/login${q}">Sign in</a></p>
          </form>`}
        </div>
      </div>`;

    const done = r => {
      ME = r.customer;
      location.replace(next);
    };
    const form = $('#f-login') || $('#f-register');
    form.addEventListener('submit', async e => {
      e.preventDefault();
      const d = formData(form);
      if (mode === 'register' && !d.username && !d.email) return formMsg(form, 'Enter a username or an email address');
      busy(form, true);
      formMsg(form, '');
      try {
        const r = await postJSON(`${ACC}/${mode === 'login' ? 'login' : 'register'}`, d);
        if (r.ok) done(r); else formMsg(form, r.message);
      } catch { formMsg(form, 'Could not reach the shop. Check your connection.'); }
      busy(form, false);
    });

    // Google Identity Services (only when a client ID is set in ERP > Constants: SHOP_GOOGLE_CLIENT_ID)
    try {
      const cfg = await getJSON(`${ACC}/config`, 'mz_acc_cfg', 300);
      if (!cfg.googleClientId) return;
      await new Promise((res, rej) => {
        if (window.google?.accounts?.id) return res();
        const s = document.createElement('script');
        s.src = 'https://accounts.google.com/gsi/client';
        s.async = true;
        s.onload = res;
        s.onerror = rej;
        document.head.appendChild(s);
      });
      google.accounts.id.initialize({
        client_id: cfg.googleClientId,
        ux_mode: 'popup',
        callback: async resp => {
          formMsg(form, 'Signing you in…', true);
          try {
            const r = await postJSON(`${ACC}/google`, { credential: resp.credential });
            if (r.ok) done(r); else formMsg(form, r.message);
          } catch { formMsg(form, 'Google sign-in failed. Please try again.'); }
        },
      });
      $('#g-wrap').classList.remove('hidden');
      google.accounts.id.renderButton($('#g-btn'), {
        type: 'standard', theme: 'outline', size: 'large', shape: 'rectangular', logo_alignment: 'center',
        text: mode === 'login' ? 'signin_with' : 'signup_with', width: Math.min(360, $('#g-btn').clientWidth || 360),
      });
    } catch { /* Google unavailable: password sign-in still works */ }
  }

  /* --- my account --- */
  let ADDR = [];
  async function renderAccount(tab) {
    setMeta({ title: 'My account – ' + shopName(), robots: 'noindex, follow', canonical: '/account' });
    $('#main').innerHTML = `
      <div class="container acct-page">
        <aside class="acct-nav">
          <div class="who">${ME.picture ? `<img class="avatar lg" src="${esc(ME.picture)}" alt="" referrerpolicy="no-referrer">` : `<span class="avatar lg">${esc((ME.name || '?').charAt(0).toUpperCase())}</span>`}
            <div><b>${esc(ME.name)}</b><small>${esc(ME.email || ME.username || '')}</small></div></div>
          <a href="/account/orders" data-tab="orders"${tab.startsWith('order') ? ' class="on"' : ''}>${I.bag} My orders</a>
          <a href="/account" data-tab="profile"${tab === 'profile' ? ' class="on"' : ''}>${I.user} Profile &amp; password</a>
          <a href="/account/addresses" data-tab="addresses"${tab === 'addresses' ? ' class="on"' : ''}>${svg('<path d="M12 22s7-6.2 7-12a7 7 0 0 0-14 0c0 5.8 7 12 7 12z"/><circle cx="12" cy="10" r="2.5"/>')} Addresses</a>
          <a href="/wishlist">${I.heart} Wishlist</a>
          <button type="button" id="sign-out">${svg('<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9"/>')} Sign out</button>
        </aside>
        <section id="acct-body"></section>
      </div>`;
    $$('.acct-nav [data-tab]').forEach(a => a.addEventListener('click', e => {
      e.preventDefault();
      history.pushState(null, '', a.getAttribute('href'));
      $$('.acct-nav [data-tab]').forEach(x => x.classList.toggle('on', x === a));
      showTab(a.dataset.tab);
    }));
    window.onpopstate = () => location.reload();
    $('#sign-out').addEventListener('click', async () => {
      await postJSON(`${ACC}/logout`).catch(() => null);
      try { window.google?.accounts?.id?.disableAutoSelect(); } catch { /* */ }
      location.href = '/';
    });
    showTab(tab);
  }

  function showTab(tab) {
    if (tab === 'addresses') return showAddresses();
    if (tab === 'orders') return showOrders();
    if (tab.startsWith('order:')) return showOrder(tab.slice(6));
    $('#acct-body').innerHTML = `
      <div class="panel">
        <h2>Profile</h2>
        <form id="f-profile" novalidate>
          <label>Full name *<input name="name" required maxlength="100" value="${esc(ME.name)}" autocomplete="name"></label>
          <div class="two">
            <label>Username<input name="username" maxlength="30" value="${esc(ME.username || '')}" autocomplete="username"></label>
            <label>Mobile number<input name="phone" type="tel" maxlength="20" value="${esc(ME.phone || '')}" autocomplete="tel"></label>
          </div>
          <label>Email ${ME.email_verified ? '<span class="tag">verified</span>' : ''}
            <input name="email" type="email" maxlength="150" value="${esc(ME.email || '')}" autocomplete="email"${ME.google && ME.email_verified ? ' readonly title="From your Google account"' : ''}></label>
          ${ME.google ? `<p class="hint">${I.shield} Linked to your Google account — you can always use “Continue with Google”.</p>` : ''}
          <div class="form-msg" role="alert"></div>
          <button type="submit" class="btn btn-green">Save profile</button>
        </form>
      </div>
      <div class="panel">
        <h2>${ME.has_password ? 'Change password' : 'Set a password'}</h2>
        ${ME.has_password ? '' : '<p class="hint">Set a password to also sign in with your username or email.</p>'}
        <form id="f-password" novalidate>
          ${ME.has_password ? `<label>Current password<span class="pw"><input name="current" type="password" autocomplete="current-password" maxlength="100" required>${eye}</span></label>` : ''}
          <label>New password<span class="pw"><input name="password" type="password" autocomplete="new-password" minlength="8" maxlength="100" required>${eye}</span></label>
          <p class="hint">At least 8 characters, with a number or symbol. You will be signed out on other devices.</p>
          <div class="form-msg" role="alert"></div>
          <button type="submit" class="btn btn-outline">${ME.has_password ? 'Change password' : 'Set password'}</button>
        </form>
      </div>`;
    const fp = $('#f-profile');
    fp.addEventListener('submit', async e => {
      e.preventDefault();
      busy(fp, true);
      const r = await postJSON(`${ACC}/updateProfile`, formData(fp)).catch(() => ({ ok: false, message: 'Could not save. Check your connection.' }));
      busy(fp, false);
      if (r.ok) { ME = r.customer; formMsg(fp, 'Saved', true); } else formMsg(fp, r.message);
    });
    const fw = $('#f-password');
    fw.addEventListener('submit', async e => {
      e.preventDefault();
      busy(fw, true);
      const r = await postJSON(`${ACC}/changePassword`, formData(fw)).catch(() => ({ ok: false, message: 'Could not save. Check your connection.' }));
      busy(fw, false);
      if (r.ok) { ME = r.customer; fw.reset(); formMsg(fw, 'Password saved', true); setTimeout(() => showTab('profile'), 1200); } else formMsg(fw, r.message);
    });
  }

  async function showAddresses() {
    const body = $('#acct-body');
    body.innerHTML = `<div class="panel"><div class="panel-head"><h2>Saved addresses</h2><button type="button" class="btn btn-green" id="addr-add">+ Add new address</button></div>
      <div id="addr-form"></div><div class="addr-grid" id="addr-list"><div class="skeleton" style="height:150px"></div></div></div>`;
    $('#addr-add').addEventListener('click', () => addressForm({}));
    try { ADDR = await getJSON(`${ACC}/addresses`); } catch (e) { if (e.status === 401) { location.href = '/account/login?next=/account/addresses'; return; } ADDR = []; }
    listAddresses();
    if (!ADDR.length) addressForm({});
  }

  function listAddresses() {
    $('#addr-list').innerHTML = ADDR.length ? ADDR.map(a => `
      <div class="addr${a.sca_default_yn === 'Y' ? ' def' : ''}">
        <div class="addr-top"><span class="tag">${esc(a.sca_type)}</span>${a.sca_default_yn === 'Y' ? '<span class="tag gold">Default</span>' : ''}</div>
        <b>${esc(a.sca_name)}</b>
        <p>${esc(a.sca_line1)}${a.sca_line2 ? ', ' + esc(a.sca_line2) : ''}${a.sca_landmark ? '<br>Near ' + esc(a.sca_landmark) : ''}<br>
          ${esc(a.sca_city)}${a.sca_district && a.sca_district !== a.sca_city ? ', ' + esc(a.sca_district) : ''}, ${esc(a.sca_state)} – ${esc(a.sca_pincode)}</p>
        <p class="muted">Mobile: ${esc(a.sca_phone)}</p>
        <div class="addr-acts">
          <button type="button" class="link" data-edit="${a.sca_id}">Edit</button>
          <button type="button" class="link" data-del="${a.sca_id}">Remove</button>
          ${a.sca_default_yn === 'Y' ? '' : `<button type="button" class="link" data-def="${a.sca_id}">Make default</button>`}
        </div>
      </div>`).join('') : '<p class="muted">No saved addresses yet.</p>';
    const list = $('#addr-list');
    list.onclick = async e => {
      const ed = e.target.closest('[data-edit]'), del = e.target.closest('[data-del]'), def = e.target.closest('[data-def]');
      if (ed) addressForm(ADDR.find(a => a.sca_id === Number(ed.dataset.edit)));
      if (del && confirm('Remove this address?')) {
        const r = await postJSON(`${ACC}/deleteAddress`, { id: Number(del.dataset.del) });
        if (r.ok) { toast('Address removed'); showAddresses(); } else toast(r.message);
      }
      if (def) {
        const a = ADDR.find(x => x.sca_id === Number(def.dataset.def));
        const r = await postJSON(`${ACC}/saveAddress`, { ...a, sca_default_yn: 'Y' });
        if (r.ok) showAddresses(); else toast(r.message);
      }
    };
  }

  function addressForm(a, onSaved) {
    const box = $('#addr-form');
    const v = k => esc(a[k] ?? '');
    box.innerHTML = `
      <form id="f-addr" class="addr-form" novalidate>
        <h3>${a.sca_id ? 'Edit address' : 'New delivery address'}</h3>
        <div class="two">
          <label>Full name *<input name="sca_name" required maxlength="100" value="${a.sca_id ? v('sca_name') : esc(ME.name || '')}" autocomplete="name"></label>
          <label>Mobile number *<input name="sca_phone" type="tel" required maxlength="14" value="${a.sca_id ? v('sca_phone') : esc(ME.phone || '')}" placeholder="10-digit mobile" autocomplete="tel"></label>
        </div>
        <div class="two">
          <label>PIN code *<input name="sca_pincode" inputmode="numeric" required maxlength="6" pattern="[1-9][0-9]{5}" value="${v('sca_pincode')}" autocomplete="postal-code"><small class="pin-msg"></small></label>
          <label>Type
            <select name="sca_type">${['Home', 'Work', 'Other'].map(t => `<option${(a.sca_type || 'Home') === t ? ' selected' : ''}>${t}</option>`).join('')}</select></label>
        </div>
        <label>Flat / house no., building *<input name="sca_line1" required maxlength="200" value="${v('sca_line1')}" autocomplete="address-line1"></label>
        <label>Street, area, locality<input name="sca_line2" maxlength="200" value="${v('sca_line2')}" autocomplete="address-line2"></label>
        <label>Landmark<input name="sca_landmark" maxlength="150" value="${v('sca_landmark')}" placeholder="e.g. opposite the bus stand"></label>
        <div class="three">
          <label>City / town *<input name="sca_city" required maxlength="100" value="${v('sca_city')}" autocomplete="address-level2"></label>
          <label>District<input name="sca_district" maxlength="100" value="${v('sca_district')}"></label>
          <label>State *<select name="sca_state" required><option value="">Choose…</option>${STATES.map(s => `<option${a.sca_state === s ? ' selected' : ''}>${s}</option>`).join('')}</select></label>
        </div>
        <label class="check"><input type="checkbox" name="sca_default_yn" value="Y"${a.sca_default_yn === 'Y' || !ADDR.length ? ' checked' : ''}> Use as my default delivery address</label>
        <div class="form-msg" role="alert"></div>
        <div class="row-btns"><button type="submit" class="btn btn-green">Save address</button>${ADDR.length ? '<button type="button" class="btn btn-outline" id="addr-cancel">Cancel</button>' : ''}</div>
      </form>`;
    const f = $('#f-addr');
    f.scrollIntoView({ behavior: 'smooth', block: 'start' });
    $('#addr-cancel')?.addEventListener('click', () => { box.innerHTML = ''; });

    // PIN code → city / district / state (India Post open API; best effort)
    const pin = f.elements.sca_pincode;
    pin.addEventListener('input', async () => {
      pin.value = pin.value.replace(/\D/g, '').slice(0, 6);
      const msg = $('.pin-msg', f);
      msg.textContent = '';
      if (!/^[1-9]\d{5}$/.test(pin.value)) return;
      try {
        const r = await fetch(`https://api.postalpincode.in/pincode/${pin.value}`);
        const d = await r.json();
        const po = d?.[0]?.Status === 'Success' ? d[0].PostOffice?.[0] : null;
        if (!po) { msg.textContent = 'PIN code not found — please check it'; return; }
        if (!f.elements.sca_city.value) f.elements.sca_city.value = po.Block && po.Block !== 'NA' ? po.Block : po.District;
        f.elements.sca_district.value = po.District || '';
        const st = STATES.find(s => s.toLowerCase() === String(po.State || '').toLowerCase());
        if (st) f.elements.sca_state.value = st;
        msg.textContent = `${po.District}, ${po.State}`;
      } catch { /* lookup unavailable: customer types it */ }
    });

    f.addEventListener('submit', async e => {
      e.preventDefault();
      const d = formData(f);
      d.sca_id = a.sca_id || 0;
      d.sca_default_yn = f.elements.sca_default_yn.checked ? 'Y' : 'N';
      if (!d.sca_name || !d.sca_line1 || !d.sca_city || !d.sca_state) return formMsg(f, 'Please fill in all fields marked *');
      if (!/^[1-9]\d{5}$/.test(d.sca_pincode)) return formMsg(f, 'Enter a valid 6-digit PIN code');
      if (!/^(\+?91)?[6-9]\d{9}$/.test(d.sca_phone.replace(/[\s-]/g, ''))) return formMsg(f, 'Enter a valid 10-digit mobile number');
      d.sca_phone = d.sca_phone.replace(/\D/g, '').slice(-10);
      busy(f, true);
      const r = await postJSON(`${ACC}/saveAddress`, d).catch(() => ({ ok: false, message: 'Could not save. Check your connection.' }));
      busy(f, false);
      if (r.ok) { toast('Address saved'); if (onSaved) onSaved(r.id); else showAddresses(); } else formMsg(f, r.message);
    });
  }

  /* ---------- orders: /checkout, /account/orders[/<no>], /track ---------- */
  const ORD = `${API}/Store/order`;
  const STEPS = ['Placed', 'Confirmed', 'Ready to Ship', 'Shipped', 'Out for Delivery', 'Delivered'];
  const STEP_LABEL = { Placed: 'Placed', Confirmed: 'Confirmed', 'Ready to Ship': 'Packed', Shipped: 'Shipped', 'Out for Delivery': 'Out for delivery', Delivered: 'Delivered' };
  const STATUS_TEXT = {
    'Pending Payment': 'Waiting for payment', Placed: 'Order placed', Confirmed: 'Confirmed', 'Ready to Ship': 'Packed — ready to ship',
    Shipped: 'Shipped', 'Out for Delivery': 'Out for delivery', Delivered: 'Delivered', Cancelled: 'Cancelled',
    RTO: 'Returning to the store', Returned: 'Returned to the store',
  };
  const statusCls = s => ({ Delivered: 'ok', Cancelled: 'bad', RTO: 'bad', Returned: 'bad', 'Pending Payment': 'warn' })[s] || 'info';
  const statusChip = s => `<span class="st st-${statusCls(s)}">${esc(STATUS_TEXT[s] || s)}</span>`;
  /** ERP times are UTC+4 without a zone; show them in the shopper's own time. */
  const toDate = d => { if (!d) return null; const s = String(d); const x = new Date(/[zZ]|[+-]\d\d:\d\d$/.test(s) ? s : s + '+04:00'); return isNaN(x) ? null : x; };
  const fmtDate = (d, time) => {
    const x = toDate(d);
    if (!x) return '';
    return x.toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) + (time ? ', ' + x.toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' }) : '');
  };
  const trackUrl = awb => `https://www.delhivery.com/track/package/${enc(awb)}`;

  function stepper(o) {
    if (['Cancelled', 'RTO', 'Returned', 'Pending Payment'].includes(o.so_status)) return '';
    const at = STEPS.indexOf(o.so_status);
    return `<ol class="stepper">${STEPS.map((s, i) => `<li class="${i < at ? 'done' : i === at ? 'now' : ''}"><span class="dot"></span><span class="lb">${STEP_LABEL[s]}</span></li>`).join('')}</ol>`;
  }
  function courierBox(o) {
    if (!o.so_awb) return '';
    return `<div class="courier">
      <div><small>Courier</small><b>${esc(o.so_courier || 'Delhivery')}</b></div>
      <div><small>Tracking no.</small><b>${esc(o.so_awb)}</b></div>
      ${o.so_courier_status ? `<div><small>Latest</small><b>${esc(o.so_courier_status)}${o.so_courier_location ? ' · ' + esc(o.so_courier_location) : ''}</b></div>` : ''}
      ${o.so_expected_date && !o.so_delivered_date ? `<div><small>Expected delivery</small><b>${fmtDate(o.so_expected_date)}</b></div>` : ''}
      ${o.so_delivered_date ? `<div><small>Delivered on</small><b>${fmtDate(o.so_delivered_date, true)}</b></div>` : ''}
      <a class="btn btn-outline btn-sm" href="${trackUrl(o.so_awb)}" target="_blank" rel="noopener">Track on Delhivery</a>
    </div>`;
  }
  function timeline(events) {
    if (!events?.length) return '';
    return `<ul class="timeline">${[...events].reverse().map((e, i) => `
      <li class="${i === 0 ? 'latest' : ''}"><span class="dot"></span><div><b>${esc(e.soe_title)}</b>${e.soe_note ? `<p>${esc(e.soe_note)}</p>` : ''}<small>${fmtDate(e.soe_date, true)}</small></div></li>`).join('')}</ul>`;
  }

  /* --- Razorpay checkout --- */
  let rzpLoading;
  function loadRazorpay() {
    if (window.Razorpay) return Promise.resolve();
    rzpLoading = rzpLoading || new Promise((ok, bad) => {
      const s = document.createElement('script');
      s.src = 'https://checkout.razorpay.com/v1/checkout.js';
      s.onload = ok; s.onerror = () => { rzpLoading = null; bad(new Error('Razorpay')); };
      document.head.appendChild(s);
    });
    return rzpLoading;
  }
  async function openPayment(pay) {
    const orderPage = `/account/orders/${enc(pay.order_no)}`;
    try { await loadRazorpay(); } catch { toast('Could not open the payment window. Check your connection.'); setTimeout(() => location.href = orderPage, 1500); return; }
    const rzp = new window.Razorpay({
      key: pay.key, amount: pay.amount, currency: pay.currency, name: pay.name, description: pay.description, order_id: pay.order_id,
      prefill: pay.prefill || {}, theme: { color: '#360E1A' },
      handler: async resp => {
        const v = await postJSON(`${ORD}/verify`, resp).catch(() => ({ ok: false }));
        location.href = orderPage + (v.ok ? '?paid=1' : '?verify=1');
      },
      modal: { ondismiss: () => { location.href = orderPage; } },
    });
    rzp.on('payment.failed', () => toast('Payment failed — you can try again or use another method.'));
    rzp.open();
  }

  /* --- /checkout --- */
  async function pageCheckout() {
    setMeta({ title: 'Checkout – ' + shopName(), robots: 'noindex, nofollow', canonical: '/checkout' });
    if (!ME) { location.replace('/account/login?next=/checkout'); return; }
    let items = Cart.items();
    if (!items.length) { location.replace('/cart'); return; }
    const main = $('#main');
    main.innerHTML = `<div class="container"><h1 class="page-title">Checkout</h1><div class="skeleton" style="height:320px;margin-bottom:3rem"></div></div>`;

    const [cfg, live, addrs] = await Promise.all([
      getJSON(`${ORD}/config`),
      fetch(`${API}/Store/getCart`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ variants: items.map(x => x.v) }) }).then(r => r.json()),
      getJSON(`${ACC}/addresses`),
    ]);
    const byId = {};
    (live || []).forEach(x => byId[x.pv_id] = x);
    const lines = items.map(x => ({ ...x, l: byId[x.v] })).filter(x => x.l && x.l.available === 'Y')
      .map(x => ({ v: x.v, q: Math.min(x.q, x.l.max_qty), name: x.l.pr_name, variant: x.l.pv_name || '', price: x.l.pv_price, mrp: x.l.pv_mrp, image: x.l.image, slug: x.l.pr_slug, cod: x.l.pr_cod_yn }));
    if (lines.length !== items.length || lines.some((x, i) => x.q !== items[i]?.q)) {
      toast('Your cart changed — some items are sold out or have less stock.', 'Review cart', '/cart');
      if (!lines.length) { location.replace('/cart'); return; }
    }
    ADDR = addrs || [];
    const ck = { addr: (ADDR.find(a => a.sca_default_yn === 'Y') || ADDR[0])?.sca_id || 0, mode: '', pin: null };

    main.innerHTML = `
      <div class="container"><h1 class="page-title">Checkout</h1>
      <div class="cart checkout">
        <div>
          <section class="panel ck-step"><div class="panel-head"><h2><span class="n">1</span> Delivery address</h2><button type="button" class="link" id="ck-add">+ Add new address</button></div>
            <div id="addr-form"></div><div class="addr-grid pick" id="ck-addr"></div><div class="pin-note" id="ck-pin"></div></section>
          <section class="panel ck-step"><h2><span class="n">2</span> Payment</h2><div class="pay-opts" id="ck-pay"></div></section>
          <section class="panel ck-step"><h2><span class="n">3</span> Review items</h2>
            <div class="ck-items">${lines.map(x => `
              <div class="ck-item"><span class="pic">${x.image ? `<img src="${imgUrl(x.image)}" alt="">` : ''}</span>
                <div><b>${esc(x.name)}</b>${x.variant ? `<small>${esc(x.variant)}</small>` : ''}<small>Qty ${x.q} × ${money(x.price)}</small></div>
                <span class="amt">${money(x.price * x.q)}</span></div>`).join('')}</div>
            <label class="ck-notes">Note for us (optional)<textarea id="ck-notes" maxlength="300" rows="2" placeholder="e.g. gift wrap, call before delivery"></textarea></label>
          </section>
        </div>
        <aside class="summary" id="summary"></aside>
      </div></div>`;

    const sub = lines.reduce((s, x) => s + x.price * x.q, 0);
    const mrp = lines.reduce((s, x) => s + (Number(x.mrp) > Number(x.price) ? x.mrp : x.price) * x.q, 0);
    const count = lines.reduce((n, x) => n + x.q, 0);
    const shipFee = cfg.freeShippingAbove > 0 && sub >= cfg.freeShippingAbove ? 0 : Number(cfg.shippingFee) || 0;
    const noCodItem = lines.find(x => x.cod !== 'Y');

    function codProblem() {
      if (!cfg.cod) return 'Not available right now';
      if (noCodItem) return `Not available for ${noCodItem.name}`;
      const tot = sub + shipFee + (Number(cfg.codFee) || 0);
      if (cfg.codMax > 0 && tot > cfg.codMax) return `Available up to ${money(cfg.codMax)}`;
      if (ck.pin && ck.pin.checkedWithCourier && !ck.pin.cod) return 'Not available at this PIN code';
      return '';
    }
    function renderAddr() {
      $('#ck-addr').innerHTML = ADDR.length ? ADDR.map(a => `
        <label class="addr${a.sca_id === ck.addr ? ' on' : ''}"><input type="radio" name="ck-addr" value="${a.sca_id}"${a.sca_id === ck.addr ? ' checked' : ''}>
          <span class="addr-top"><span class="tag">${esc(a.sca_type)}</span></span>
          <b>${esc(a.sca_name)}</b><p>${esc(a.sca_line1)}${a.sca_line2 ? ', ' + esc(a.sca_line2) : ''}<br>${esc(a.sca_city)}, ${esc(a.sca_state)} – ${esc(a.sca_pincode)}</p>
          <p class="muted">Mobile: ${esc(a.sca_phone)}</p></label>`).join('') : '';
      if (!ADDR.length && !$('#f-addr')) addressForm({}, saved);
      checkPin();
    }
    async function checkPin() {
      const a = ADDR.find(x => x.sca_id === ck.addr);
      ck.pin = null;
      $('#ck-pin').innerHTML = '';
      if (a) {
        try { ck.pin = await getJSON(`${ORD}/serviceability?pin=${enc(a.sca_pincode)}`); } catch { ck.pin = null; }
        if (ck.pin?.checkedWithCourier) $('#ck-pin').innerHTML = ck.pin.serviceable
          ? `<span class="ok">${I.truck || ''} Delivery available to ${esc(a.sca_pincode)}</span>`
          : `<span class="err">Sorry, we cannot deliver to ${esc(a.sca_pincode)} yet. Please choose another address.</span>`;
      }
      renderPay();
    }
    function renderPay() {
      const codWhy = codProblem();
      if (!ck.mode || (ck.mode === 'COD' && codWhy) || (ck.mode === 'Prepaid' && !cfg.online)) ck.mode = cfg.online ? 'Prepaid' : (codWhy ? '' : 'COD');
      $('#ck-pay').innerHTML = `
        ${cfg.online ? `<label class="pay${ck.mode === 'Prepaid' ? ' on' : ''}"><input type="radio" name="ck-pay" value="Prepaid"${ck.mode === 'Prepaid' ? ' checked' : ''}>
          <span><b>Pay online</b><small>UPI, cards, net banking, wallets — secured by Razorpay</small></span></label>` : ''}
        <label class="pay${ck.mode === 'COD' ? ' on' : ''}${codWhy ? ' off' : ''}"><input type="radio" name="ck-pay" value="COD"${ck.mode === 'COD' ? ' checked' : ''}${codWhy ? ' disabled' : ''}>
          <span><b>Cash on delivery</b><small>${codWhy ? esc(codWhy) : (Number(cfg.codFee) > 0 ? `${money(cfg.codFee)} extra · pay when it arrives` : 'Pay when it arrives')}</small></span></label>
        ${!cfg.online && codWhy ? '<p class="err">No payment method is available for this order. Please contact us on WhatsApp.</p>' : ''}`;
      renderSummary();
    }
    function renderSummary() {
      const codFee = ck.mode === 'COD' ? Number(cfg.codFee) || 0 : 0;
      const total = sub + shipFee + codFee;
      const blocked = !ck.addr || !ck.mode || (ck.pin?.checkedWithCourier && !ck.pin.serviceable) || (cfg.minOrder > 0 && sub < cfg.minOrder);
      $('#summary').innerHTML = `
        <h3>Order summary</h3>
        <div class="r"><span>Items (${count})</span><span>${money(mrp)}</span></div>
        ${mrp > sub ? `<div class="r save"><span>Discount</span><span>− ${money(mrp - sub)}</span></div>` : ''}
        <div class="r"><span>Delivery</span><span>${shipFee ? money(shipFee) : '<span class="free">Free</span>'}</span></div>
        ${codFee ? `<div class="r"><span>Cash on delivery charge</span><span>${money(codFee)}</span></div>` : ''}
        <div class="r total"><span>Total</span><span>${money(total)}</span></div>
        ${cfg.minOrder > 0 && sub < cfg.minOrder ? `<p class="err">Minimum order is ${money(cfg.minOrder)}</p>` : ''}
        ${!shipFee || !(cfg.freeShippingAbove > 0) ? '' : `<p class="note">Add ${money(cfg.freeShippingAbove - sub)} more for free delivery.</p>`}
        <div class="form-msg" id="ck-msg" role="alert"></div>
        <button type="button" class="btn btn-green btn-block" id="ck-place"${blocked ? ' disabled' : ''}>${ck.mode === 'COD' ? 'Place order' : `Pay ${money(total)}`}</button>
        <p class="note">Prices include GST. By placing the order you agree to our terms and return policy.</p>`;
      $('#ck-place').onclick = place;
    }
    function saved(id) { getJSON(`${ACC}/addresses`).then(list => { ADDR = list || []; ck.addr = id || ck.addr || ADDR[0]?.sca_id || 0; $('#addr-form').innerHTML = ''; renderAddr(); }); }
    async function place() {
      const btn = $('#ck-place'), msg = $('#ck-msg');
      btn.disabled = true; btn.classList.add('loading'); msg.textContent = '';
      const r = await postJSON(`${ORD}/place`, {
        address_id: ck.addr, payment_mode: ck.mode, notes: $('#ck-notes').value.trim(),
        items: lines.map(x => ({ variant: x.v, qty: x.q })),
      }).catch(() => ({ ok: false, message: 'Could not place the order. Check your connection and try again.' }));
      if (!r.ok) { btn.disabled = false; btn.classList.remove('loading'); msg.className = 'form-msg err'; msg.textContent = r.message; return; }
      Cart.replace([]);   // the order holds the stock now
      if (r.pay) return openPayment(r.pay);
      location.href = `/account/orders/${enc(r.no)}?placed=1` + (r.payError ? '&payerr=1' : '');
    }

    $('#ck-add').onclick = () => addressForm({}, saved);
    $('#ck-addr').onchange = e => { if (e.target.name === 'ck-addr') { ck.addr = Number(e.target.value); renderAddr(); } };
    $('#ck-pay').onchange = e => { if (e.target.name === 'ck-pay') { ck.mode = e.target.value; renderPay(); } };
    renderAddr();
  }

  /* --- /account/orders --- */
  async function showOrders() {
    const body = $('#acct-body');
    body.innerHTML = `<div class="panel"><h2>My orders</h2><div id="ord-list"><div class="skeleton" style="height:110px"></div></div></div>`;
    let list = [];
    try { list = await getJSON(`${ORD}/list`); } catch (e) { if (e.status === 401) { location.href = '/account/login?next=/account/orders'; return; } }
    $('#ord-list').innerHTML = list.length ? list.map(o => `
      <a class="ord-row" href="/account/orders/${enc(o.so_no)}">
        <span class="pic">${o.first_image ? `<img src="${imgUrl(o.first_image)}" alt="" loading="lazy">` : ''}</span>
        <span class="mid"><b>${esc(o.first_item || 'Order')}${o.line_count > 1 ? ` <span class="muted">+ ${o.line_count - 1} more</span>` : ''}</b>
          <small>Order ${esc(o.so_no)} · ${fmtDate(o.so_date)} · ${money(o.so_total)}</small>
          ${o.so_courier_status && !['Delivered', 'Cancelled'].includes(o.so_status) ? `<small class="muted">Delhivery: ${esc(o.so_courier_status)}</small>` : ''}
          ${o.so_status === 'Delivered' && o.so_delivered_date ? `<small class="muted">Delivered ${fmtDate(o.so_delivered_date)}</small>` : ''}</span>
        <span class="right">${statusChip(o.so_status)}</span>
      </a>`).join('') : `<div class="empty small">${I.bag}<p>No orders yet.</p><a class="btn btn-green" href="/shop">Start shopping</a></div>`;
  }

  /* --- /account/orders/<no> --- */
  async function showOrder(no) {
    const body = $('#acct-body');
    body.innerHTML = `<div class="panel"><div class="skeleton" style="height:260px"></div></div>`;
    let d;
    try { d = await getJSON(`${ORD}/detail?no=${enc(no)}`); }
    catch (e) {
      if (e.status === 401) { location.href = '/account/login?next=' + enc(location.pathname); return; }
      body.innerHTML = `<div class="panel"><h2>Order not found</h2><a class="link" href="/account/orders">Back to my orders</a></div>`; return;
    }
    const o = d.order, q = new URLSearchParams(location.search);
    setMeta({ title: `Order ${o.so_no} – ${shopName()}`, robots: 'noindex, nofollow' });
    const banner = q.get('placed') || q.get('paid')
      ? (o.so_status === 'Pending Payment'
        ? `<div class="banner warn">Your order is saved but <b>the payment is not complete</b>. Pay below within an hour to confirm it.</div>`
        : `<div class="banner ok">${I.check || ''} <b>Thank you! Your order is placed.</b> We will let you know when it ships.</div>`)
      : q.get('verify') ? `<div class="banner warn">We are confirming your payment with Razorpay. This page will show “Order placed” within a few minutes.</div>` : '';
    const wa = waLink(`Hi ${shopName()}, I have a question about my order ${o.so_no}`);
    body.innerHTML = `
      ${banner}
      <div class="panel ord">
        <div class="ord-head">
          <div><a class="link small" href="/account/orders">← My orders</a><h2>Order ${esc(o.so_no)}</h2><small class="muted">Placed ${fmtDate(o.so_date, true)}</small></div>
          <div class="right">${statusChip(o.so_status)}</div>
        </div>
        ${stepper(o)}
        ${o.so_status === 'Cancelled' ? `<p class="muted">${o.so_cancel_reason ? 'Reason: ' + esc(o.so_cancel_reason) : ''}${o.so_payment_status === 'Refund Due' ? '<br>Your online payment will be refunded to the same account in 5–7 working days.' : ''}${o.so_payment_status === 'Refunded' ? '<br>Your payment has been refunded.' : ''}</p>` : ''}
        ${courierBox(o)}
        <div class="ord-acts">
          ${o.can_pay === 'Y' ? `<button type="button" class="btn btn-green" id="o-pay">Pay ${money(o.so_total)} now</button>` : ''}
          ${o.can_cancel === 'Y' ? '<button type="button" class="btn btn-outline" id="o-cancel">Cancel order</button>' : ''}
          ${wa ? `<a class="btn btn-wa" href="${esc(wa)}" target="_blank" rel="noopener">${I.wa} Help with this order</a>` : ''}
        </div>
      </div>
      <div class="ord-grid">
        <div class="panel"><h3>Items</h3>${d.items.map(i => `
          <div class="ck-item"><a class="pic" href="/p/${enc(i.soi_slug || '')}">${i.soi_image ? `<img src="${imgUrl(i.soi_image)}" alt="">` : ''}</a>
            <div><b>${esc(i.soi_name)}</b>${i.soi_variant_name ? `<small>${esc(i.soi_variant_name)}</small>` : ''}<small>Qty ${i.soi_qty} × ${money(i.soi_price)}</small></div>
            <span class="amt">${money(i.soi_total)}</span></div>`).join('')}
          <div class="sum">
            <div class="r"><span>Items</span><span>${money(o.so_items_total)}</span></div>
            <div class="r"><span>Delivery</span><span>${Number(o.so_shipping_fee) ? money(o.so_shipping_fee) : 'Free'}</span></div>
            ${Number(o.so_cod_fee) ? `<div class="r"><span>Cash on delivery charge</span><span>${money(o.so_cod_fee)}</span></div>` : ''}
            <div class="r total"><span>Total</span><span>${money(o.so_total)}</span></div>
            <div class="r"><span>Payment</span><span>${o.so_payment_mode === 'COD' ? 'Cash on delivery' : 'Online'} · ${esc(o.so_payment_status)}</span></div>
          </div>
        </div>
        <div class="panel"><h3>Delivery address</h3>
          <p><b>${esc(o.so_ship_name)}</b><br>${esc(o.so_ship_line1)}${o.so_ship_line2 ? ', ' + esc(o.so_ship_line2) : ''}${o.so_ship_landmark ? '<br>Near ' + esc(o.so_ship_landmark) : ''}<br>
            ${esc(o.so_ship_city)}, ${esc(o.so_ship_state)} – ${esc(o.so_ship_pincode)}<br><span class="muted">Mobile: ${esc(o.so_ship_phone)}</span></p>
          ${o.so_customer_notes ? `<h3>Your note</h3><p class="muted">${esc(o.so_customer_notes)}</p>` : ''}
          <h3>Order updates</h3>${timeline(d.events)}
        </div>
      </div>`;

    $('#o-pay')?.addEventListener('click', async e => {
      e.target.disabled = true;
      const r = await postJSON(`${ORD}/pay`, { no: o.so_no }).catch(() => ({ ok: false, message: 'Check your connection.' }));
      if (r.ok && r.pay) openPayment(r.pay); else { e.target.disabled = false; toast(r.message || 'Could not start the payment'); }
    });
    $('#o-cancel')?.addEventListener('click', async e => {
      const reason = prompt('Why do you want to cancel? (optional)', '');
      if (reason === null) return;
      e.target.disabled = true;
      const r = await postJSON(`${ORD}/cancel`, { no: o.so_no, reason }).catch(() => ({ ok: false, message: 'Check your connection.' }));
      if (r.ok) { toast('Order cancelled'); showOrder(no); } else { e.target.disabled = false; toast(r.message); }
    });
    // keep it live while the parcel moves
    if (!['Delivered', 'Cancelled', 'Returned'].includes(o.so_status)) {
      clearTimeout(window.__ordTimer);
      window.__ordTimer = setTimeout(() => { if (document.visibilityState === 'visible' && location.pathname.includes(o.so_no)) showOrder(no); }, 120000);
    }
  }

  /* --- /track (no sign-in: order no. + delivery mobile) --- */
  function pageTrack() {
    setMeta({ title: 'Track your order – ' + shopName(), description: 'Track your Mizara Fancy Store order with your order number and mobile number.', canonical: '/track', robots: 'noindex, follow' });
    const q = new URLSearchParams(location.search);
    $('#main').innerHTML = `
      <div class="container track-page">
        <div class="auth-card">
          <h1 class="page-title" style="margin-top:0">Track your order</h1>
          <form id="f-track" novalidate>
            <label>Order number<input name="no" required maxlength="12" placeholder="e.g. MZ26000123" value="${esc(q.get('no') || '')}" autocapitalize="characters"></label>
            <label>Mobile number used for delivery<input name="phone" type="tel" required maxlength="14" placeholder="10-digit mobile" autocomplete="tel"></label>
            <div class="form-msg" role="alert"></div>
            <button type="submit" class="btn btn-green btn-block">Track</button>
          </form>
          ${ME ? '<p class="hint">Signed in? See every order under <a class="link" href="/account/orders">My orders</a>.</p>' : ''}
        </div>
        <div id="track-out"></div>
      </div>`;
    const f = $('#f-track');
    f.addEventListener('submit', async e => {
      e.preventDefault();
      const d = formData(f);
      busy(f, true); formMsg(f, '');
      let r;
      try { r = await getJSON(`${ORD}/track?no=${enc(d.no.trim())}&phone=${enc(d.phone)}`); }
      catch (err) { r = { ok: false, message: err.status === 429 ? 'Too many tries. Please wait a minute.' : 'Could not check right now. Please try again.' }; }
      busy(f, false);
      if (!r.ok) { $('#track-out').innerHTML = ''; return formMsg(f, r.message); }
      const o = r.order;
      $('#track-out').innerHTML = `
        <div class="panel ord">
          <div class="ord-head"><div><h2>Order ${esc(o.so_no)}</h2><small class="muted">Placed ${fmtDate(o.so_date)} · ${o.so_item_count} item${o.so_item_count > 1 ? 's' : ''} · ${money(o.so_total)} · ship to ${esc(o.ship_to)}</small></div>
            <div class="right">${statusChip(o.so_status)}</div></div>
          ${stepper(o)}${courierBox(o)}
          <div class="ck-items">${(r.items || []).map(i => `<div class="ck-item"><span class="pic">${i.soi_image ? `<img src="${imgUrl(i.soi_image)}" alt="">` : ''}</span><div><b>${esc(i.soi_name)}</b>${i.soi_variant_name ? `<small>${esc(i.soi_variant_name)}</small>` : ''}<small>Qty ${i.soi_qty}</small></div></div>`).join('')}</div>
          <h3>Order updates</h3>${timeline(r.events)}
        </div>`;
    });
    if (q.get('no')) f.elements.phone.focus();
  }

  /* ---------- start ---------- */
  async function init() {
    const [site, cats, me] = await Promise.all([
      getJSON(`${API}/Public/getSite`, 'mz_site', 60).catch(() => null),
      getJSON(`${API}/Store/getCategories`, 'mz_cats', 120).catch(() => []),
      getJSON(`${ACC}/me`).catch(() => null),
    ]);
    if (site) { SITE = site; S = site.settings || {}; }
    CATS = Array.isArray(cats) ? cats : [];
    ME = me?.customer || null;
    renderHeader();
    renderFooter();
    const page = document.body.dataset.page;
    try {
      if (page === 'home') await pageHome();
      else if (page === 'list') pageList();
      else if (page === 'product') await pageProduct();
      else if (page === 'cart') await pageCart();
      else if (page === 'wishlist') pageWishlist();
      else if (page === 'account') await pageAccount();
      else if (page === 'checkout') await pageCheckout();
      else if (page === 'track') pageTrack();
    } catch (e) {
      console.error(e);
      $('#main').innerHTML = `<div class="container notfound">${I.sad}<h1>Something went wrong</h1><p class="muted">Please refresh the page.</p></div>`;
    }
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
