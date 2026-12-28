import { Component, OnDestroy, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClickedEvent } from 'ag-grid-community';
import Chart from 'chart.js/auto';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
declare var $: any;

const GREEN = '#07533D', GOLD = '#CFA86E', TEAL = '#669999';
const PALETTE = [GREEN, GOLD, TEAL, '#A9844A', '#2e8b57', '#e0a458', '#4f6d7a', '#b5651d', '#8fbc8f', '#999'];

type By = 'supplier' | 'group' | 'brand';

/**
 * Offline ERP > Purchase Dashboard: purchases and purchase returns from Qbizo (report "purchaseDash", StockMovement
 * VoucherType 2 / 4) for the chosen period — totals vs the period before, per day, weekly comparison, by supplier /
 * item group / brand (Table | Graph), sales vs purchases (Qbizo "daily" + "salesMix": what was sold and what it cost against
 * what was bought, in total, per day and per category / group / brand) and the purchase bills (click → lines → item).
 * Only the summary loads with the page (purchaseDash for the period and the period before + the weekly report). Sales vs
 * purchases reads every sales line of the period, so it runs only when asked; the bills list is shown only when opened.
 * Same data as the staff app screen.
 */
@Component({
  selector: 'app-qbizo-purchases',
  templateUrl: './qbizo-purchases.component.html',
  styleUrls: ['./qbizo-purchases.component.css']
})
export class QbizoPurchasesComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  presets = [
    { key: 'today', label: 'Today' }, { key: 'yesterday', label: 'Yesterday' }, { key: 'week', label: 'This week' },
    { key: 'month', label: 'This month' }, { key: 'lastmonth', label: 'Last month' }, { key: '30', label: 'Last 30 days' },
    { key: 'year', label: 'This year' }, { key: 'custom', label: 'Custom' },
  ];
  preset = 'month';
  from = '';
  to = '';

  kpi: any = null;
  prev: any = null;
  daily: any[] = [];
  suppliers: any[] = [];
  groups: any[] = [];
  brands: any[] = [];
  bills: any[] = [];

  by: By = 'supplier';
  view: 'table' | 'graph' = 'table';
  billSupplier: any = null;    // bills list filtered to one supplier
  billType = 'All';

  weeks: any[] = [];
  weekCmp: any = null;

  // sales vs purchases
  svp: any = null;               // { netSales, sales, cost, profit, purchases, diff, ratio }
  svpDays: any[] = [];
  svpMix: any[] = [];            // salesMix rows (category, item_group, brand, qty, sales, profit)
  svpBy: 'category' | 'group' | 'brand' = 'group';
  svpView: 'table' | 'graph' = 'table';
  svpRows: any[] = [];
  svpTotal: any[] = [];
  svpWanted = false;            // asked for once: reloads with every new period
  svpLoading = false;
  showBills = false;            // bills list is opened on demand (summary only by default)

  openBill: any = null;
  billLines: any[] = [];
  billLoading = false;

  private charts: { [k: string]: Chart } = {};

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.applyPreset('month', false);
    this.qbizo.onChange(() => this.init());
    await this.init();
  }
  ngOnDestroy(): void { Object.values(this.charts).forEach(c => c.destroy()); }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) { this.load(); this.loadWeeks(); }
  }
  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  // ───────── dates ─────────
  private iso(d: Date): string { return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; }
  applyPreset(key: string, reload = true) {
    this.preset = key;
    const t = new Date(); t.setHours(0, 0, 0, 0);
    const d = (y: number, m: number, day: number) => new Date(y, m, day);
    let f = t, e = t;
    switch (key) {
      case 'today': break;
      case 'yesterday': f = e = new Date(t.getTime() - 86400000); break;
      case 'week': { const wd = (t.getDay() + 6) % 7; f = new Date(t.getTime() - wd * 86400000); break; }
      case 'month': f = d(t.getFullYear(), t.getMonth(), 1); break;
      case 'lastmonth': f = d(t.getFullYear(), t.getMonth() - 1, 1); e = d(t.getFullYear(), t.getMonth(), 0); break;
      case '30': f = new Date(t.getTime() - 29 * 86400000); break;
      case 'year': f = d(t.getFullYear(), 0, 1); break;
      case 'custom': return;
    }
    this.from = this.iso(f);
    this.to = this.iso(e);
    if (reload) this.load();
  }
  /** Same-length period just before the chosen one (for the ▲▼ on the cards). */
  private prevRange(): { from: string, to: string } {
    const f = new Date(this.from + 'T00:00:00'), t = new Date(this.to + 'T00:00:00');
    const days = Math.round((t.getTime() - f.getTime()) / 86400000) + 1;
    if (this.preset === 'month' || this.preset === 'lastmonth') {
      const pf = new Date(f.getFullYear(), f.getMonth() - 1, 1);
      const pt = new Date(f.getFullYear(), f.getMonth() - 1, Math.min(t.getDate(), new Date(f.getFullYear(), f.getMonth(), 0).getDate()));
      return { from: this.iso(pf), to: this.iso(this.preset === 'lastmonth' ? new Date(f.getFullYear(), f.getMonth(), 0) : pt) };
    }
    return { from: this.iso(new Date(f.getTime() - days * 86400000)), to: this.iso(new Date(f.getTime() - 86400000)) };
  }

  // ───────── loading ─────────
  async load() {
    if (!this.from || !this.to) return;
    this.loading = true;
    this.error = '';
    // summary only: the sales queries (Sales vs purchases) run on demand, see loadSvp()
    const [r, p] = await Promise.all([
      this.qbizo.report('purchaseDash', { from: this.from, to: this.to }),
      this.qbizo.report('purchaseDash', this.prevRange()),
    ]);
    this.loading = false;
    if (!r.ok) { this.error = r.message || 'Could not load the purchases'; this.kpi = null; return; }
    const s = r.sets || [];
    this.kpi = s[0]?.[0] || null;
    this.prev = p.ok ? p.sets?.[0]?.[0] || null : null;
    this.daily = this.fillDays(s[1] || []);
    this.suppliers = s[2] || [];
    this.groups = s[3] || [];
    this.brands = s[4] || [];
    this.bills = s[5] || [];
    if (this.billSupplier && !this.suppliers.some(x => +x.supplier_id === +this.billSupplier.supplier_id)) this.billSupplier = null;
    this.buildSvp(null, null);
    setTimeout(() => this.drawCharts(), 30);
    if (this.svpWanted) this.loadSvp();
  }

  /** Sales vs purchases for the period (Qbizo "daily" + "salesMix"): only when asked, it reads every sales line. */
  async loadSvp() {
    if (!this.kpi || this.svpLoading) return;
    this.svpWanted = true;
    this.svpLoading = true;
    const period = this.from + '|' + this.to;
    const [sd, sm] = await Promise.all([
      this.qbizo.report('daily', { from: this.from, to: this.to }),
      this.qbizo.report('salesMix', { from: this.from, to: this.to, split: 'total' }),
    ]);
    this.svpLoading = false;
    // the period changed meanwhile: read it again for the new period (once its summary is in)
    if (period !== this.from + '|' + this.to) { if (this.kpi && !this.loading) this.loadSvp(); return; }
    this.buildSvp(sd.ok ? sd.sets?.[0] || [] : null, sm.ok ? sm.sets?.[0] || [] : null);
    setTimeout(() => this.drawSvp(), 30);
  }

  /** Every day of the period (days with no purchase show as 0) unless the period is long. */
  private fillDays(rows: any[]): any[] {
    const f = new Date(this.from + 'T00:00:00'), t = new Date(this.to + 'T00:00:00');
    const n = Math.round((t.getTime() - f.getTime()) / 86400000) + 1;
    if (n > 120) return rows;
    const map = new Map(rows.map(r => [String(r.day).slice(0, 10), r]));
    const out = [];
    for (let i = 0; i < n; i++) {
      const d = this.iso(new Date(f.getFullYear(), f.getMonth(), f.getDate() + i));
      out.push(map.get(d) || { day: d, bills: 0, qty: 0, purchases: 0, return_bills: 0, returns: 0, net: 0 });
    }
    return out;
  }

  // ───────── sales vs purchases ─────────
  /** Totals, per day and per category / group / brand. Cost of sales = line sales − line profit (Qbizo cost of what was
   *  sold); stock added = net purchases − cost of sales (above 0: bought more than sold, at cost). */
  private buildSvp(days: any[] | null, mix: any[] | null) {
    if (!days || !mix) { this.svp = null; this.svpDays = []; this.svpMix = []; this.svpRows = []; this.svpTotal = []; return; }
    const sum = (rows: any[], k: string) => rows.reduce((t, r) => t + Number(r[k] || 0), 0);
    const lineSales = sum(mix, 'sales'), profit = sum(mix, 'profit');
    const cost = lineSales - profit, purchases = Number(this.kpi?.net || 0);
    this.svp = { netSales: sum(days, 'net_sales'), sales: lineSales, cost, profit, purchases, diff: purchases - cost,
      ratio: cost > 0 ? purchases * 100 / cost : null };
    const pur = new Map(this.daily.map(d => [String(d.day).slice(0, 10), d]));
    const sal = new Map(days.map((d: any) => [String(d.day).slice(0, 10), d]));
    const keys = [...new Set([...pur.keys(), ...sal.keys()])].sort();
    this.svpDays = keys.map(k => ({ day: k, sales: Number(sal.get(k)?.net_sales || 0), cost: Number(sal.get(k)?.sales || 0) - Number(sal.get(k)?.profit || 0),
      purchases: Number(pur.get(k)?.net || 0) }));
    this.svpMix = mix;
    this.applySvp();
  }
  /** Joins sales and purchases on the category / group / brand name (empty, "Other" and "No group" are one). */
  applySvp() {
    const by = this.svpBy;
    const name = (r: any) => {
      const v = String((by === 'category' ? r.category : by === 'brand' ? r.brand : r.item_group) ?? '').trim();
      return !v || v === 'Other' || v === 'No group' ? (by === 'brand' ? 'GENERAL' : by === 'group' ? 'No group' : 'Other') : v;
    };
    const map = new Map<string, any>();
    const row = (n: string) => { const k = n.toUpperCase(); let x = map.get(k);
      if (!x) { x = { name: n, sold: 0, sales: 0, cost: 0, bought: 0, purchases: 0 }; map.set(k, x); } return x; };
    for (const m of this.svpMix) { const x = row(name(m)); x.sold += +m.qty || 0; x.sales += +m.sales || 0; x.cost += (+m.sales || 0) - (+m.profit || 0); }
    const src = by === 'brand' ? this.brands : this.groups;
    for (const p of src) {
      if (by === 'category') { const x = row(name(p)); x.bought += +p.qty || 0; x.purchases += +p.net || 0; continue; }
      const x = row(name(p)); x.bought += +p.qty || 0; x.purchases += +p.net || 0;
    }
    const rows = [...map.values()].map(x => ({ ...x, diff: x.purchases - x.cost, ratio: x.cost > 0 ? x.purchases * 100 / x.cost : null }))
      .sort((a, b) => (b.sales + b.purchases) - (a.sales + a.purchases));
    this.svpRows = rows;
    const s = (k: string) => rows.reduce((t, r) => t + Number(r[k] || 0), 0);
    const cost = s('cost'), purchases = s('purchases');
    this.svpTotal = rows.length ? [{ name: `Total (${rows.length})`, sold: s('sold'), sales: s('sales'), cost, bought: s('bought'), purchases,
      diff: purchases - cost, ratio: cost > 0 ? purchases * 100 / cost : null }] : [];
    setTimeout(() => this.drawSvpBy(), 30);
  }
  svpRowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : null;
  setSvpBy(b: 'category' | 'group' | 'brand') { this.svpBy = b; this.applySvp(); }
  setSvpView(v: 'table' | 'graph') { this.svpView = v; setTimeout(() => this.drawSvpBy(), 30); }
  get svpByLabel(): string { return this.svpBy === 'category' ? 'Category' : this.svpBy === 'brand' ? 'Brand' : 'Group'; }

  private svpColCache: { [k: string]: ColDef[] } = {};
  get svpCols(): ColDef[] {
    return this.svpColCache[this.svpBy] ??= [
      { headerName: this.svpByLabel, field: 'name', minWidth: 170, flex: 2, cellStyle: { fontWeight: '600' } },
      { headerName: 'Sold qty', field: 'sold', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value) },
      { headerName: 'Sales', field: 'sales', type: 'rightAligned', minWidth: 105, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value) },
      { headerName: 'Cost of sales', field: 'cost', type: 'rightAligned', minWidth: 110, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value),
        headerTooltip: 'What the sold items cost (sales − profit)' },
      { headerName: 'Bought qty', field: 'bought', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value) },
      { headerName: 'Purchases', field: 'purchases', type: 'rightAligned', minWidth: 105, filter: 'agNumberColumnFilter', cellStyle: { fontWeight: 'bold' },
        valueFormatter: p => this.money(p.value), headerTooltip: 'Purchases less returns to suppliers, at cost' },
      { headerName: 'Bought − sold', field: 'diff', type: 'rightAligned', minWidth: 110, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value),
        cellStyle: (p: any) => p.node?.rowPinned ? null as any : { fontWeight: 'bold', color: p.value > 0 ? '#A9844A' : p.value < 0 ? GREEN : '#555' },
        headerTooltip: 'Purchases − cost of sales: above 0 = stock grew (bought more than sold), below 0 = stock ran down' },
      { headerName: 'Bought / sold', field: 'ratio', type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter',
        valueFormatter: p => p.value == null ? (p.data?.purchases > 0 ? 'no sales' : '—') : p.value.toFixed(0) + '%',
        headerTooltip: 'Purchases as % of cost of sales (100% = bought as much as was sold)' },
    ];
  }

  /** This week so far vs the same days last week, day by day, and the last 5 weeks (each vs the week before). */
  async loadWeeks() {
    const today = new Date(); today.setHours(0, 0, 0, 0);
    const mon = new Date(today); mon.setDate(today.getDate() - ((today.getDay() + 6) % 7));
    const add = (d: Date, n: number) => { const x = new Date(d); x.setDate(x.getDate() + n); return x; };
    const r = await this.qbizo.report('purchaseDash', { from: this.iso(add(mon, -35)), to: this.iso(today) });
    if (!r.ok) { this.weeks = []; this.weekCmp = null; return; }
    const byDay = new Map<string, any>((r.sets?.[1] || []).map((d: any) => [String(d.day).slice(0, 10), d]));
    const sum = (from: Date, to: Date) => {
      const t = { bills: 0, purchases: 0, returns: 0, net: 0 };
      for (let d = new Date(from); d <= to; d = add(d, 1)) {
        const x = byDay.get(this.iso(d));
        if (x) { t.bills += +x.bills || 0; t.purchases += +x.purchases || 0; t.returns += +x.returns || 0; t.net += +x.net || 0; }
      }
      return t;
    };
    const daysSoFar = Math.round((today.getTime() - mon.getTime()) / 86400000);
    const chg = (a: number, b: number) => b ? (a - b) * 100 / b : null;
    const fmt = (d: Date) => d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short' });
    const weeks = [];
    for (let w = 0; w < 5; w++) {
      const from = add(mon, -7 * w), to = w === 0 ? today : add(from, 6);
      const t = sum(from, to), p = sum(add(from, -7), add(to, -7));
      weeks.push({ label: (w === 0 ? 'This week' : w === 1 ? 'Last week' : w + ' weeks ago') + ' · ' + fmt(from) + ' – ' + fmt(to),
        ...t, change: chg(t.net, p.net), current: w === 0 });
    }
    this.weeks = weeks;
    const lastSame = sum(add(mon, -7), add(today, -7));
    const val = (d: Date) => +(byDay.get(this.iso(d))?.net || 0);
    this.weekCmp = {
      cur: weeks[0].net, prev: lastSame.net, change: chg(weeks[0].net, lastSame.net), days: daysSoFar + 1,
      curDays: [0, 1, 2, 3, 4, 5, 6].map(i => i <= daysSoFar ? val(add(mon, i)) : null),
      prevDays: [0, 1, 2, 3, 4, 5, 6].map(i => val(add(mon, i - 7))),
    };
    setTimeout(() => this.drawWeeks(), 30);
  }

  // ───────── KPIs ─────────
  get avgBill() { return this.kpi?.bills ? this.kpi.purchases / this.kpi.bills : 0; }
  get perDay() { return this.kpi?.days_with_purchases ? this.kpi.net / this.kpi.days_with_purchases : 0; }
  get topSupplier() { return this.suppliers[0] || null; }
  change(cur: any, prev: any): number | null { const a = Number(cur), b = Number(prev); return prev == null || !b ? null : (a - b) * 100 / Math.abs(b); }
  arrow(c: number) { return (c >= 0 ? '▲ ' : '▼ ') + Math.abs(c).toFixed(1) + '%'; }
  get periodLabel(): string {
    if (this.preset !== 'custom') return this.presets.find(p => p.key === this.preset)?.label || '';
    return this.from === this.to ? this.dayShort(this.from) : `${this.dayShort(this.from)} – ${this.dayShort(this.to)}`;
  }

  // ───────── by supplier / group / brand ─────────
  get byRows(): any[] { return this.by === 'group' ? this.groups : this.by === 'brand' ? this.brands : this.suppliers; }
  get byTotal(): any[] {
    const rows = this.byRows;
    if (!rows.length) return [];
    const s = (k: string) => rows.reduce((t, r) => t + Number(r[k] || 0), 0);
    const name = `Total (${rows.length})`;
    return [{ supplier: name, item_group: name, brand: name, bills: this.kpi?.bills, items: this.kpi?.items, qty: s('qty'),
      purchases: s('purchases'), returns: s('returns'), net: s('net'), suppliers: this.kpi?.suppliers, _total: true }];
  }
  setBy(b: By) { this.by = b; setTimeout(() => this.drawBy(), 30); }
  setView(v: 'table' | 'graph') { this.view = v; setTimeout(() => this.drawBy(), 30); }

  private colCache: { [k: string]: ColDef[] } = {};
  get byCols(): ColDef[] { return this.colCache[this.by] ??= this.buildCols(this.by); }
  private buildCols(by: By): ColDef[] {
    const money = (h: string, f: string, extra: ColDef = {}): ColDef => ({ headerName: h, field: f, type: 'rightAligned', minWidth: 110,
      filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value), ...extra });
    const cnt = (h: string, f: string, tip = ''): ColDef => ({ headerName: h, field: f, type: 'rightAligned', minWidth: 80,
      filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value), headerTooltip: tip || undefined });
    const share: ColDef = { headerName: 'Share', colId: 'share', type: 'rightAligned', minWidth: 80,
      valueGetter: p => p.node?.rowPinned || !this.kpi?.net ? null : Number(p.data?.net || 0) * 100 / Number(this.kpi.net),
      valueFormatter: p => p.value == null ? '' : p.value.toFixed(1) + '%' };
    if (by === 'supplier') return [
      { headerName: 'Supplier', field: 'supplier', minWidth: 200, flex: 2, cellStyle: { fontWeight: '600' }, tooltipValueGetter: p => p.node?.rowPinned ? '' : 'Click to see this supplier\'s bills' },
      { headerName: 'Phone', field: 'phone', minWidth: 110, valueFormatter: p => p.value ?? '' },
      cnt('Bills', 'bills'), cnt('Items', 'items', 'Different items bought'), cnt('Qty', 'qty'),
      money('Purchases', 'purchases'), money('Returns', 'returns'), money('Net', 'net', { cellStyle: { fontWeight: 'bold' } }), share,
      { headerName: 'Last bought', field: 'last_date', minWidth: 100, valueFormatter: p => p.node?.rowPinned ? '' : this.dayShort(p.value) },
    ];
    return [
      by === 'group'
        ? { headerName: 'Group', field: 'item_group', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } }
        : { headerName: 'Brand', field: 'brand', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } },
      ...(by === 'group' ? [{ headerName: 'Category', field: 'category', minWidth: 120, valueFormatter: (p: any) => p.node?.rowPinned ? '' : (p.value ?? '') } as ColDef] : []),
      cnt('Items', 'items', 'Different items bought'), cnt('Qty', 'qty'), cnt('Suppliers', 'suppliers'),
      money('Purchases', 'purchases'), money('Returns', 'returns'), money('Net', 'net', { cellStyle: { fontWeight: 'bold' } }), share,
    ];
  }
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  rowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : (this.by === 'supplier' ? { cursor: 'pointer' } : null);
  onByRow(e: RowClickedEvent) {
    if (e.node.rowPinned || this.by !== 'supplier') return;
    this.billSupplier = e.data;
    this.showBills = true;
    setTimeout(() => document.getElementById('pd-bills')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 30);
  }

  // ───────── bills ─────────
  get billRows(): any[] {
    return this.bills.filter(b => (!this.billSupplier || +b.supplier_id === +this.billSupplier.supplier_id) && (this.billType === 'All' || b.type === this.billType));
  }
  get billTotal(): any[] {
    const rows = this.billRows;
    if (!rows.length) return [];
    return [{ supplier: `Total (${rows.length} bills)`, lines: rows.reduce((t, b) => t + +b.lines, 0), qty: rows.reduce((t, b) => t + +b.qty, 0),
      amount: rows.reduce((t, b) => t + (b.type === 'Return' ? -1 : 1) * +b.amount, 0) }];
  }
  billCols: ColDef[] = [
    { headerName: 'Date', field: 'date', minWidth: 110, valueFormatter: p => p.node?.rowPinned ? '' : `${this.dayShort(p.value)} ${p.data?.time || ''}` },
    { headerName: 'Bill no', field: 'bill_no', minWidth: 90, valueFormatter: p => p.value ?? '' },
    { headerName: 'Type', field: 'type', minWidth: 90,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${p.value === 'Return' ? 'badge-danger' : 'badge-success'}">${p.value}</span>` },
    { headerName: 'Supplier', field: 'supplier', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } },
    { headerName: 'Lines', field: 'lines', type: 'rightAligned', minWidth: 70, valueFormatter: p => this.num(p.value) },
    { headerName: 'Qty', field: 'qty', type: 'rightAligned', minWidth: 80, valueFormatter: p => this.num(p.value) },
    { headerName: 'Amount', field: 'amount', type: 'rightAligned', minWidth: 110, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => this.money(p.value) },
  ];
  billRowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  async onBillRow(e: RowClickedEvent) {
    if (e.node.rowPinned) return;
    this.openBill = e.data;
    this.billLines = [];
    this.billLoading = true;
    $('#pdBillModal').modal('show');
    const r = await this.qbizo.report('purchaseBill', { id: e.data.id, type: e.data.vtype });
    this.billLoading = false;
    if (r.ok) { this.openBill = { ...e.data, ...(r.sets?.[0]?.[0] || {}) }; this.billLines = r.sets?.[1] || []; }
    else this.billLines = [];
  }
  openItem(x: any) {
    if (!x?.code) return;
    $('#pdBillModal').one('hidden.bs.modal', () => this.router.navigate(['/qbizo-items'], { queryParams: { q: x.code } })).modal('hide');
  }

  // ───────── charts ─────────
  private draw(key: string, cfg: any) {
    this.charts[key]?.destroy();
    const el = document.getElementById('pd-' + key) as HTMLCanvasElement | null;
    if (!el) return;
    cfg.options = { responsive: true, maintainAspectRatio: false, ...cfg.options };
    this.charts[key] = new Chart(el, cfg);
  }
  private moneyTick = (v: any) => '₹' + this.short(Number(v));

  drawCharts() {
    this.draw('daily', {
      type: 'bar',
      data: {
        labels: this.daily.map(d => this.dayShort(d.day)),
        datasets: [
          { type: 'bar', label: 'Purchases', data: this.daily.map(d => d.purchases), backgroundColor: GREEN, borderRadius: 4, order: 2, yAxisID: 'y' },
          { type: 'bar', label: 'Returns', data: this.daily.map(d => d.returns), backgroundColor: '#d9534f', borderRadius: 4, order: 2, yAxisID: 'y' },
          { type: 'line', label: 'Bills', data: this.daily.map(d => d.bills), borderColor: GOLD, backgroundColor: GOLD, borderDash: [4, 4], pointRadius: 2, tension: .3, order: 0, yAxisID: 'y2' },
        ],
      },
      options: {
        interaction: { mode: 'index', intersect: false },
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => c.dataset.yAxisID === 'y2' ? ` ${c.dataset.label}: ${c.raw}` : ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, y2: { position: 'right', beginAtZero: true, grid: { display: false }, title: { display: true, text: 'Bills' } }, x: { grid: { display: false } } },
      },
    });
    const top = this.suppliers.slice(0, 7);
    const rest = this.suppliers.slice(7).reduce((s, x) => s + Number(x.net || 0), 0);
    this.draw('sup', {
      type: 'doughnut',
      data: { labels: [...top.map(x => this.cut(x.supplier, 22)), ...(rest ? ['Others'] : [])],
              datasets: [{ data: [...top.map(x => x.net), ...(rest ? [rest] : [])], backgroundColor: PALETTE }] },
      options: { cutout: '62%', plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.label}: ${this.money(c.raw)}` } } } },
    });
    this.drawWeeks();
    this.drawBy();
    this.drawSvp();
  }
  private drawSvp() {
    if (!this.svp) return;
    const d = this.svpDays;
    this.draw('svp', {
      type: 'bar',
      data: { labels: d.map(x => this.dayShort(x.day)), datasets: [
        { type: 'bar', label: 'Net sales', data: d.map(x => x.sales), backgroundColor: GREEN, borderRadius: 4, order: 2 },
        { type: 'bar', label: 'Net purchases', data: d.map(x => x.purchases), backgroundColor: GOLD, borderRadius: 4, order: 2 },
        { type: 'line', label: 'Cost of sales', data: d.map(x => x.cost), borderColor: TEAL, backgroundColor: TEAL, borderDash: [4, 4], pointRadius: 2, tension: .3, order: 0 }] },
      options: {
        interaction: { mode: 'index', intersect: false },
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } },
      },
    });
    this.drawSvpBy();
  }
  private drawSvpBy() {
    if (this.svpView !== 'graph') return;
    const rows = this.svpRows.slice(0, 15);
    this.draw('svp-by', {
      type: 'bar',
      data: { labels: rows.map(r => this.cut(r.name, 24)), datasets: [
        { label: 'Cost of sales', data: rows.map(r => r.cost), backgroundColor: GREEN, borderRadius: 4 },
        { label: 'Purchases', data: rows.map(r => r.purchases), backgroundColor: GOLD, borderRadius: 4 }] },
      options: {
        indexAxis: 'y',
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { x: { ticks: { callback: this.moneyTick } }, y: { grid: { display: false } } },
      },
    });
  }
  private drawWeeks() {
    const w = this.weekCmp;
    if (!w) return;
    this.draw('weeks', {
      type: 'bar',
      data: { labels: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'], datasets: [
        { label: 'Last week', data: w.prevDays, backgroundColor: '#d9c9a3', borderRadius: 4 },
        { label: 'This week', data: w.curDays, backgroundColor: GREEN, borderRadius: 4 }] },
      options: {
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${c.raw == null ? 'not yet' : this.money(c.raw)}` } } },
        scales: { y: { ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } },
      },
    });
  }
  private drawBy() {
    if (this.view !== 'graph') return;
    const rows = this.byRows.slice(0, 15);
    const name = (r: any) => this.cut(this.by === 'group' ? r.item_group : this.by === 'brand' ? r.brand : r.supplier, 24);
    this.draw('by', {
      type: 'bar',
      data: { labels: rows.map(name), datasets: [
        { label: 'Purchases', data: rows.map(r => r.purchases), backgroundColor: GREEN, borderRadius: 4 },
        { label: 'Returns', data: rows.map(r => r.returns), backgroundColor: GOLD, borderRadius: 4 }] },
      options: {
        indexAxis: 'y',
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { x: { ticks: { callback: this.moneyTick } }, y: { grid: { display: false } } },
        onClick: (_: any, els: any[]) => { if (els.length && this.by === 'supplier') { this.billSupplier = rows[els[0].index]; this.showBills = true; document.getElementById('pd-bills')?.scrollIntoView({ behavior: 'smooth' }); } },
      },
    });
  }
  downloadChart(key: string, name: string) {
    const c = this.charts[key];
    if (!c) return;
    const a = document.createElement('a');
    a.href = c.toBase64Image('image/png', 1);
    a.download = `${name}-${this.from}-${this.to}.png`;
    a.click();
  }

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }

  // ───────── format ─────────
  money(v: any, dp = 0): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  num(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(0) + 'k' : String(Math.round(n)); }
  dayShort(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }); }
  cut(s: any, n: number): string { const t = String(s ?? ''); return t.length > n ? t.slice(0, n - 1) + '…' : t; }
  pctOf(a: any, b: any): string { const x = Number(a), y = Number(b); return y ? (x * 100 / y).toFixed(1) + '%' : '—'; }
}
