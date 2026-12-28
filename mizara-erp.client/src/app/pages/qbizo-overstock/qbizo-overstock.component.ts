import { Component, OnDestroy, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClickedEvent } from 'ag-grid-community';
import Chart from 'chart.js/auto';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

const GREEN = '#07533D', GOLD = '#CFA86E', TEAL = '#669999';

type View = 'items' | 'supplier' | 'group' | 'brand';

/**
 * Offline ERP > Over-purchased Items (Qbizo report "overPurchase"): items bought in the chosen purchase period that hold
 * more stock than N days of sales at the pace of the last M days — the excess pieces and their cost, sell-through since
 * they were bought, days the stock lasts. Items list or grouped by supplier / group / brand (Table | Graph); row → item.
 * Same report as the staff app screen (opened from the Purchase Dashboard).
 */
@Component({
  selector: 'app-qbizo-overstock',
  templateUrl: './qbizo-overstock.component.html',
  styleUrls: ['./qbizo-overstock.component.css']
})
export class QbizoOverstockComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  presets = [
    { key: 'month', label: 'This month' }, { key: 'lastmonth', label: 'Last month' }, { key: '3m', label: 'Last 3 months' },
    { key: '6m', label: 'Last 6 months' }, { key: 'year', label: 'This year' }, { key: 'custom', label: 'Custom' },
  ];
  preset = '3m';
  from = '';
  to = '';
  days = 30;      // sales pace over the last N days
  cover = 60;     // stock for this many days of sales is enough

  rows: any[] = [];
  status = 'All';
  search = '';
  filtered: any[] = [];
  total: any[] = [];
  view: View = 'items';
  show: 'table' | 'graph' = 'table';
  groupRows: any[] = [];
  groupTotal: any[] = [];

  private charts: { [k: string]: Chart } = {};

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.applyPreset('3m', false);
    this.qbizo.onChange(() => this.init());
    await this.init();
  }
  ngOnDestroy(): void { Object.values(this.charts).forEach(c => c.destroy()); }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }
  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  private iso(d: Date): string { return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; }
  applyPreset(key: string, reload = true) {
    this.preset = key;
    const t = new Date(); t.setHours(0, 0, 0, 0);
    let f = t, e = t;
    switch (key) {
      case 'month': f = new Date(t.getFullYear(), t.getMonth(), 1); break;
      case 'lastmonth': f = new Date(t.getFullYear(), t.getMonth() - 1, 1); e = new Date(t.getFullYear(), t.getMonth(), 0); break;
      case '3m': f = new Date(t.getFullYear(), t.getMonth() - 3, t.getDate() + 1); break;
      case '6m': f = new Date(t.getFullYear(), t.getMonth() - 6, t.getDate() + 1); break;
      case 'year': f = new Date(t.getFullYear(), 0, 1); break;
      case 'custom': return;
    }
    this.from = this.iso(f);
    this.to = this.iso(e);
    if (reload) this.load();
  }

  async load() {
    if (!this.from || !this.to) return;
    this.loading = true;
    this.error = '';
    const r = await this.qbizo.report('overPurchase', { from: this.from, to: this.to, days: this.days, cover: this.cover });
    this.loading = false;
    if (!r.ok) { this.error = r.message || 'Could not load the report'; this.rows = []; }
    else this.rows = r.sets?.[0] ?? [];
    this.apply();
  }

  apply() {
    const q = this.search.trim().toLowerCase();
    this.filtered = this.rows.filter(r => (this.status === 'All' || r.status === this.status)
      && (!q || `${r.item} ${r.code} ${r.supplier} ${r.item_group} ${r.brand} ${r.category}`.toLowerCase().includes(q)));
    const s = (rows: any[], k: string) => rows.reduce((t, r) => t + Number(r[k] || 0), 0);
    const f = this.filtered;
    this.total = f.length ? [{ item: `Total (${f.length} items)`, bought: s(f, 'bought'), bought_value: s(f, 'bought_value'), sold_since: s(f, 'sold_since'),
      stock: s(f, 'stock'), stock_value: s(f, 'stock_value'), excess_qty: s(f, 'excess_qty'), excess_value: s(f, 'excess_value'), _total: true }] : [];
    if (this.view !== 'items') this.buildGroups();
    setTimeout(() => this.draw(), 30);
  }

  setView(v: View) { this.view = v; if (v !== 'items') this.buildGroups(); setTimeout(() => this.draw(), 30); }
  setShow(s: 'table' | 'graph') { this.show = s; setTimeout(() => this.draw(), 30); }

  private key(r: any): string {
    const v = String((this.view === 'supplier' ? r.supplier : this.view === 'group' ? r.item_group : r.brand) ?? '').trim();
    return v || (this.view === 'brand' ? 'GENERAL' : this.view === 'group' ? 'No group' : 'Unknown');
  }
  private buildGroups() {
    const map = new Map<string, any>();
    for (const r of this.filtered) {
      const n = this.key(r), k = n.toUpperCase();
      let g = map.get(k);
      if (!g) { g = { name: n, items: 0, notSold: 0, bought_value: 0, stock: 0, stock_value: 0, excess_qty: 0, excess_value: 0 }; map.set(k, g); }
      g.items++; if (r.status === 'Not sold') g.notSold++;
      g.bought_value += +r.bought_value || 0; g.stock += +r.stock || 0; g.stock_value += +r.stock_value || 0;
      g.excess_qty += +r.excess_qty || 0; g.excess_value += +r.excess_value || 0;
    }
    this.groupRows = [...map.values()].sort((a, b) => b.excess_value - a.excess_value);
    const s = (k: string) => this.groupRows.reduce((t, r) => t + Number(r[k] || 0), 0);
    this.groupTotal = this.groupRows.length ? [{ name: `Total (${this.groupRows.length})`, items: s('items'), notSold: s('notSold'), bought_value: s('bought_value'),
      stock: s('stock'), stock_value: s('stock_value'), excess_qty: s('excess_qty'), excess_value: s('excess_value') }] : [];
  }

  // ───────── KPIs ─────────
  get excessValue() { return this.filtered.reduce((t, r) => t + Number(r.excess_value || 0), 0); }
  get stockValue() { return this.filtered.reduce((t, r) => t + Number(r.stock_value || 0), 0); }
  get excessQty() { return this.filtered.reduce((t, r) => t + Number(r.excess_qty || 0), 0); }
  count(s: string) { return this.rows.filter(r => r.status === s).length; }
  get viewLabel(): string { return this.view === 'supplier' ? 'Supplier' : this.view === 'group' ? 'Group' : 'Brand'; }

  // ───────── grids ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  statusClass(s: string) { return s === 'Not sold' ? 'badge-danger' : s === 'No recent sales' ? 'badge-warning' : s === 'Heavily over' ? 'badge-warning' : 'badge-info'; }
  private pin = (f: (p: any) => string) => (p: any) => p.node?.rowPinned ? '' : f(p);

  cols: ColDef[] = [
    { headerName: 'Item', field: 'item', minWidth: 200, flex: 2, pinned: 'left', cellStyle: { fontWeight: '600' },
      tooltipValueGetter: p => p.node?.rowPinned ? '' : `${p.data?.item} · ${p.data?.code} — click to open` },
    { headerName: 'Code', field: 'code', minWidth: 80, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Status', field: 'status', minWidth: 120,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.statusClass(p.value)}">${p.value}</span>` },
    { headerName: 'Group', field: 'item_group', minWidth: 110, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Brand', field: 'brand', minWidth: 100, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Supplier', field: 'supplier', minWidth: 140, valueFormatter: this.pin(p => p.value ?? ''), headerTooltip: 'Supplier of the latest purchase in the period' },
    { headerName: 'Bought', field: 'bought', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value),
      headerTooltip: 'Pieces bought in the period (less returns to suppliers)' },
    { headerName: 'Sold since', field: 'sold_since', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value),
      headerTooltip: 'Pieces sold since the first purchase in the period' },
    { headerName: 'Sell-through', field: 'sell_through', type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter',
      valueFormatter: this.pin(p => p.value == null ? '' : Number(p.value).toFixed(0) + '%'),
      cellStyle: (p: any) => p.node?.rowPinned || p.value == null ? null as any : { fontWeight: 'bold', color: p.value < 25 ? '#d9534f' : p.value < 50 ? '#c27c0e' : GREEN },
      headerTooltip: 'Sold since ÷ bought' },
    { headerName: 'Sells / day', field: 'avg_daily', type: 'rightAligned', minWidth: 95, filter: 'agNumberColumnFilter',
      valueFormatter: this.pin(p => +p.value > 0 ? this.num(p.value) : 'none') },
    { headerName: 'Stock', field: 'stock', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value) },
    { headerName: 'Lasts', field: 'days_cover', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter',
      valueFormatter: this.pin(p => p.value == null ? 'no sales' : `${this.num(p.value)} d`), headerTooltip: 'Days the stock lasts at the current sales pace' },
    { headerName: 'Excess', field: 'excess_qty', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', cellStyle: { fontWeight: 'bold' },
      valueFormatter: p => this.num(p.value), headerTooltip: `Pieces above what the chosen days of sales need` },
    { headerName: 'Excess value', field: 'excess_value', type: 'rightAligned', minWidth: 110, filter: 'agNumberColumnFilter', sort: 'desc',
      cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value), headerTooltip: 'Excess pieces × average cost in the period' },
    { headerName: 'Stock value', field: 'stock_value', type: 'rightAligned', minWidth: 105, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value) },
    { headerName: 'Cost', field: 'unit_cost', type: 'rightAligned', minWidth: 85, valueFormatter: this.pin(p => this.money(p.value, 2)) },
    { headerName: 'Last bought', field: 'last_buy', minWidth: 95, valueFormatter: this.pin(p => this.day(p.value)) },
    { headerName: 'Last sold', field: 'last_sale', minWidth: 90, valueFormatter: this.pin(p => this.day(p.value) || 'never') },
  ];

  private groupColCache: { [k: string]: ColDef[] } = {};
  get groupCols(): ColDef[] {
    return this.groupColCache[this.view] ??= [
      { headerName: this.viewLabel, field: 'name', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } },
      { headerName: 'Items', field: 'items', type: 'rightAligned', minWidth: 75, valueFormatter: p => this.num(p.value) },
      { headerName: 'Not sold', field: 'notSold', type: 'rightAligned', minWidth: 85, valueFormatter: p => this.num(p.value), headerTooltip: 'Items not sold at all since bought' },
      { headerName: 'Bought (period)', field: 'bought_value', type: 'rightAligned', minWidth: 120, valueFormatter: p => this.money(p.value) },
      { headerName: 'Stock', field: 'stock', type: 'rightAligned', minWidth: 80, valueFormatter: p => this.num(p.value) },
      { headerName: 'Stock value', field: 'stock_value', type: 'rightAligned', minWidth: 110, valueFormatter: p => this.money(p.value) },
      { headerName: 'Excess', field: 'excess_qty', type: 'rightAligned', minWidth: 80, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => this.num(p.value) },
      { headerName: 'Excess value', field: 'excess_value', type: 'rightAligned', minWidth: 115, cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value) },
    ];
  }

  rowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  groupRowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  onRow(e: RowClickedEvent) { if (!e.node.rowPinned && e.data?.code) this.router.navigate(['/qbizo-items'], { queryParams: { q: e.data.code } }); }
  /** A supplier / group / brand row shows its items. */
  onGroupRow(e: RowClickedEvent) { if (e.node.rowPinned) return; this.search = e.data.name; this.view = 'items'; this.apply(); }

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
  exportCsv(grid: AgGridAngular) { grid.api.exportDataAsCsv({ fileName: `over-purchased-${this.from}-${this.to}.csv` }); }

  // ───────── charts ─────────
  private draw() {
    if (this.show !== 'graph') return;
    const items = this.view === 'items';
    const rows = (items ? this.filtered : this.groupRows).slice(0, 15);
    this.charts['g']?.destroy();
    const el = document.getElementById('os-graph') as HTMLCanvasElement | null;
    if (!el) return;
    this.charts['g'] = new Chart(el, {
      type: 'bar',
      data: { labels: rows.map(r => this.cut(items ? r.item : r.name, 26)), datasets: [
        { label: 'Excess value', data: rows.map(r => r.excess_value), backgroundColor: GOLD, borderRadius: 4 },
        { label: 'Stock value', data: rows.map(r => r.stock_value), backgroundColor: GREEN, borderRadius: 4 }] },
      options: {
        responsive: true, maintainAspectRatio: false, indexAxis: 'y',
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { x: { ticks: { callback: (v: any) => '₹' + this.short(Number(v)) } }, y: { grid: { display: false } } },
      } as any,
    });
  }
  downloadChart() {
    const c = this.charts['g'];
    if (!c) return;
    const a = document.createElement('a');
    a.href = c.toBase64Image('image/png', 1);
    a.download = `over-purchased-${this.view}-${this.from}-${this.to}.png`;
    a.click();
  }

  // ───────── format ─────────
  money(v: any, dp = 0): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  num(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(0) + 'k' : String(Math.round(n)); }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: '2-digit' }); }
  cut(s: any, n: number): string { const t = String(s ?? ''); return t.length > n ? t.slice(0, n - 1) + '…' : t; }
}
