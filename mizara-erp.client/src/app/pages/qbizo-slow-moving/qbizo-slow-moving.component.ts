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
 * Offline ERP > Slow-moving Items (Qbizo report "slowMoving"): items in stock that sell slower than N days of stock at the
 * pace of the last M days, or not at all — stock and its cost, sales per day, days the stock lasts, days since the last
 * sale. Items in for less than the chosen days are left out. Items list or grouped by supplier / group / brand
 * (Table | Graph); row → item. Same report as the staff app screen (opened from Stock Ageing and the Purchase Dashboard).
 */
@Component({
  selector: 'app-qbizo-slow-moving',
  templateUrl: './qbizo-slow-moving.component.html',
  styleUrls: ['./qbizo-slow-moving.component.css']
})
export class QbizoSlowMovingComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  days = 60;      // sales pace over the last N days
  cover = 90;     // slow = stock lasts more than this many days
  within = 30;    // leave out items in for less than this many days

  statuses = ['Never sold', 'Stopped selling', 'Very slow', 'Slow'];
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
    this.qbizo.onChange(() => this.init());
    await this.init();
  }
  ngOnDestroy(): void { Object.values(this.charts).forEach(c => c.destroy()); }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }
  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  async load() {
    this.loading = true;
    this.error = '';
    const r = await this.qbizo.report('slowMoving', { days: this.days, cover: this.cover, within: this.within });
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
    this.total = f.length ? [{ item: `Total (${f.length} items)`, stock: s(f, 'stock'), stock_value: s(f, 'stock_value'), sell_value: s(f, 'sell_value'),
      sold: s(f, 'sold'), _total: true }] : [];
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
      if (!g) { g = { name: n, items: 0, never: 0, stopped: 0, stock: 0, stock_value: 0, sell_value: 0, idle: 0 }; map.set(k, g); }
      g.items++;
      if (r.status === 'Never sold') g.never++;
      if (r.status === 'Stopped selling') g.stopped++;
      g.stock += +r.stock || 0; g.stock_value += +r.stock_value || 0; g.sell_value += +r.sell_value || 0;
      g.idle = Math.max(g.idle, +r.idle_days || 0);
    }
    this.groupRows = [...map.values()].sort((a, b) => b.stock_value - a.stock_value);
    const s = (k: string) => this.groupRows.reduce((t, r) => t + Number(r[k] || 0), 0);
    this.groupTotal = this.groupRows.length ? [{ name: `Total (${this.groupRows.length})`, items: s('items'), never: s('never'), stopped: s('stopped'),
      stock: s('stock'), stock_value: s('stock_value'), sell_value: s('sell_value') }] : [];
  }

  // ───────── KPIs ─────────
  get stockValue() { return this.filtered.reduce((t, r) => t + Number(r.stock_value || 0), 0); }
  get sellValue() { return this.filtered.reduce((t, r) => t + Number(r.sell_value || 0), 0); }
  get pieces() { return this.filtered.reduce((t, r) => t + Number(r.stock || 0), 0); }
  count(s: string) { return this.rows.filter(r => r.status === s).length; }
  value(s: string) { return this.rows.filter(r => r.status === s).reduce((t, r) => t + Number(r.stock_value || 0), 0); }
  get viewLabel(): string { return this.view === 'supplier' ? 'Supplier' : this.view === 'group' ? 'Group' : 'Brand'; }

  // ───────── grids ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  statusClass(s: string) { return s === 'Never sold' ? 'badge-danger' : s === 'Stopped selling' ? 'badge-warning' : s === 'Very slow' ? 'badge-warning' : 'badge-info'; }
  private pin = (f: (p: any) => string) => (p: any) => p.node?.rowPinned ? '' : f(p);

  cols: ColDef[] = [
    { headerName: 'Item', field: 'item', minWidth: 200, flex: 2, pinned: 'left', cellStyle: { fontWeight: '600' },
      tooltipValueGetter: p => p.node?.rowPinned ? '' : `${p.data?.item} · ${p.data?.code} — click to open` },
    { headerName: 'Code', field: 'code', minWidth: 80, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Status', field: 'status', minWidth: 120,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.statusClass(p.value)}">${p.value}</span>` },
    { headerName: 'Group', field: 'item_group', minWidth: 110, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Brand', field: 'brand', minWidth: 100, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Supplier', field: 'supplier', minWidth: 140, valueFormatter: this.pin(p => p.value ?? ''), headerTooltip: 'Supplier of the latest purchase' },
    { headerName: 'Stock', field: 'stock', type: 'rightAligned', minWidth: 80, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value) },
    { headerName: 'Sold', field: 'sold', type: 'rightAligned', minWidth: 75, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value),
      headerTooltip: 'Pieces sold (less returns) in the pace period' },
    { headerName: 'Sells / day', field: 'avg_daily', type: 'rightAligned', minWidth: 95, filter: 'agNumberColumnFilter',
      valueFormatter: this.pin(p => +p.value > 0 ? this.num(p.value) : 'none'), headerTooltip: 'Average over the pace period (from the item\'s first purchase when newer)' },
    { headerName: 'Lasts', field: 'days_cover', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', cellStyle: { fontWeight: 'bold' },
      valueFormatter: this.pin(p => p.value == null ? 'no sales' : `${this.num(p.value)} d`), headerTooltip: 'Days the stock lasts at the current sales pace' },
    { headerName: 'Idle', field: 'idle_days', type: 'rightAligned', minWidth: 80, filter: 'agNumberColumnFilter',
      valueFormatter: this.pin(p => p.value == null ? '' : `${p.value} d`),
      cellStyle: (p: any) => p.node?.rowPinned ? null as any : { color: +p.value > 60 ? '#d9534f' : +p.value > 30 ? '#c27c0e' : '#555' },
      headerTooltip: 'Days since the last sale (since it came in when never sold)' },
    { headerName: 'Stock value', field: 'stock_value', type: 'rightAligned', minWidth: 110, filter: 'agNumberColumnFilter', sort: 'desc',
      cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value), headerTooltip: 'Stock × latest purchase cost' },
    { headerName: 'At MRP', field: 'sell_value', type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value),
      headerTooltip: 'Stock × selling price' },
    { headerName: 'Cost', field: 'unit_cost', type: 'rightAligned', minWidth: 80, valueFormatter: this.pin(p => this.money(p.value, 2)) },
    { headerName: 'Price', field: 'sell_price', type: 'rightAligned', minWidth: 80, valueFormatter: this.pin(p => this.money(p.value, 2)) },
    { headerName: 'In since', field: 'first_in', minWidth: 95, valueFormatter: this.pin(p => this.day(p.value)), headerTooltip: 'First purchase (or item created)' },
    { headerName: 'Last bought', field: 'last_buy', minWidth: 95, valueFormatter: this.pin(p => this.day(p.value)) },
    { headerName: 'Last sold', field: 'last_sale', minWidth: 90, valueFormatter: this.pin(p => this.day(p.value) || 'never') },
  ];

  private groupColCache: { [k: string]: ColDef[] } = {};
  get groupCols(): ColDef[] {
    return this.groupColCache[this.view] ??= [
      { headerName: this.viewLabel, field: 'name', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } },
      { headerName: 'Items', field: 'items', type: 'rightAligned', minWidth: 75, valueFormatter: p => this.num(p.value) },
      { headerName: 'Never sold', field: 'never', type: 'rightAligned', minWidth: 95, valueFormatter: p => this.num(p.value) },
      { headerName: 'Stopped', field: 'stopped', type: 'rightAligned', minWidth: 85, valueFormatter: p => this.num(p.value), headerTooltip: 'Sold before, no sales in the pace period' },
      { headerName: 'Stock', field: 'stock', type: 'rightAligned', minWidth: 80, valueFormatter: p => this.num(p.value) },
      { headerName: 'Stock value', field: 'stock_value', type: 'rightAligned', minWidth: 115, cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value) },
      { headerName: 'At MRP', field: 'sell_value', type: 'rightAligned', minWidth: 105, valueFormatter: p => this.money(p.value) },
      { headerName: 'Longest idle', field: 'idle', type: 'rightAligned', minWidth: 100, valueFormatter: p => p.node?.rowPinned ? '' : `${p.value} d` },
    ];
  }

  rowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  onRow(e: RowClickedEvent) { if (!e.node.rowPinned && e.data?.code) this.router.navigate(['/qbizo-items'], { queryParams: { q: e.data.code } }); }
  /** A supplier / group / brand row shows its items. */
  onGroupRow(e: RowClickedEvent) { if (e.node.rowPinned) return; this.search = e.data.name; this.view = 'items'; this.apply(); }

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
  exportCsv(grid: AgGridAngular) { grid.api.exportDataAsCsv({ fileName: `slow-moving-${this.days}d-${this.cover}d.csv` }); }

  // ───────── charts ─────────
  private draw() {
    if (this.show !== 'graph') return;
    const items = this.view === 'items';
    const rows = (items ? this.filtered : this.groupRows).slice(0, 15);
    this.charts['g']?.destroy();
    const el = document.getElementById('sm-graph') as HTMLCanvasElement | null;
    if (!el) return;
    this.charts['g'] = new Chart(el, {
      type: 'bar',
      data: { labels: rows.map(r => this.cut(items ? r.item : r.name, 26)), datasets: [
        { label: 'Stock value (cost)', data: rows.map(r => r.stock_value), backgroundColor: GOLD, borderRadius: 4 },
        { label: 'At MRP', data: rows.map(r => r.sell_value), backgroundColor: GREEN, borderRadius: 4 }] },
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
    a.download = `slow-moving-${this.view}.png`;
    a.click();
  }

  // ───────── format ─────────
  money(v: any, dp = 0): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  num(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(0) + 'k' : String(Math.round(n)); }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: '2-digit' }); }
  cut(s: any, n: number): string { const t = String(s ?? ''); return t.length > n ? t.slice(0, n - 1) + '…' : t; }
}
