import { Component, OnDestroy, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClickedEvent } from 'ag-grid-community';
import Chart from 'chart.js/auto';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

const RED = '#d9534f', TEAL = '#669999';

type View = 'items' | 'supplier' | 'group' | 'brand';

/**
 * Offline ERP > Negative Stock (Qbizo report "negativeStock"): items with a warehouse / batch stock row below zero — the
 * negative pieces and where, the item's total stock, short value at cost, bought / sold totals, last purchase and sale.
 * Status: Never purchased / Item negative (total below zero: a purchase or stock entry is missing) / Batch / warehouse
 * only (stock sits in another batch or warehouse). Items or grouped by supplier / group / brand (Table | Graph); row → item.
 * Same report as the staff app screen (opened from Stock Ageing and the Purchase Dashboard).
 */
@Component({
  selector: 'app-qbizo-negative-stock',
  templateUrl: './qbizo-negative-stock.component.html',
  styleUrls: ['../qbizo-slow-moving/qbizo-slow-moving.component.css']
})
export class QbizoNegativeStockComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  statuses = ['Never purchased', 'Item negative', 'Batch / warehouse only'];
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
    const r = await this.qbizo.report('negativeStock', {});
    this.loading = false;
    if (!r.ok) { this.error = r.message || 'Could not load the report'; this.rows = []; }
    else this.rows = r.sets?.[0] ?? [];
    this.apply();
  }

  apply() {
    const q = this.search.trim().toLowerCase();
    this.filtered = this.rows.filter(r => (this.status === 'All' || r.status === this.status)
      && (!q || `${r.item} ${r.code} ${r.supplier} ${r.item_group} ${r.brand} ${r.category} ${r.warehouses}`.toLowerCase().includes(q)));
    const s = (rows: any[], k: string) => rows.reduce((t, r) => t + Number(r[k] || 0), 0);
    const f = this.filtered;
    this.total = f.length ? [{ item: `Total (${f.length} items)`, negative_qty: s(f, 'negative_qty'), stock: s(f, 'stock'), short_value: s(f, 'short_value'),
      bought_total: s(f, 'bought_total'), sold_total: s(f, 'sold_total'), _total: true }] : [];
    if (this.view !== 'items') this.buildGroups();
    setTimeout(() => this.draw(), 30);
  }

  setView(v: View) { this.view = v; if (v !== 'items') this.buildGroups(); setTimeout(() => this.draw(), 30); }
  setShow(s: 'table' | 'graph') { this.show = s; setTimeout(() => this.draw(), 30); }

  private key(r: any): string {
    const v = String((this.view === 'supplier' ? r.supplier : this.view === 'group' ? r.item_group : r.brand) ?? '').trim();
    return v || (this.view === 'brand' ? 'GENERAL' : this.view === 'group' ? 'No group' : 'No purchase');
  }
  private buildGroups() {
    const map = new Map<string, any>();
    for (const r of this.filtered) {
      const n = this.key(r), k = n.toUpperCase();
      let g = map.get(k);
      if (!g) { g = { name: n, items: 0, itemNeg: 0, batchOnly: 0, negative_qty: 0, short_value: 0 }; map.set(k, g); }
      g.items++;
      if (r.status === 'Batch / warehouse only') g.batchOnly++; else g.itemNeg++;
      g.negative_qty += +r.negative_qty || 0; g.short_value += +r.short_value || 0;
    }
    this.groupRows = [...map.values()].sort((a, b) => b.short_value - a.short_value);
    const s = (k: string) => this.groupRows.reduce((t, r) => t + Number(r[k] || 0), 0);
    this.groupTotal = this.groupRows.length ? [{ name: `Total (${this.groupRows.length})`, items: s('items'), itemNeg: s('itemNeg'), batchOnly: s('batchOnly'),
      negative_qty: s('negative_qty'), short_value: s('short_value') }] : [];
  }

  // ───────── KPIs ─────────
  get shortValue() { return this.filtered.reduce((t, r) => t + Number(r.short_value || 0), 0); }
  get pieces() { return this.filtered.reduce((t, r) => t + Number(r.negative_qty || 0), 0); }
  count(s: string) { return this.rows.filter(r => r.status === s).length; }
  get viewLabel(): string { return this.view === 'supplier' ? 'Supplier' : this.view === 'group' ? 'Group' : 'Brand'; }

  // ───────── grids ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  statusClass(s: string) { return s === 'Batch / warehouse only' ? 'badge-info' : s === 'Never purchased' ? 'badge-danger' : 'badge-warning'; }
  private pin = (f: (p: any) => string) => (p: any) => p.node?.rowPinned ? '' : f(p);

  cols: ColDef[] = [
    { headerName: 'Item', field: 'item', minWidth: 200, flex: 2, pinned: 'left', cellStyle: { fontWeight: '600' },
      tooltipValueGetter: p => p.node?.rowPinned ? '' : `${p.data?.item} · ${p.data?.code} — click to open` },
    { headerName: 'Code', field: 'code', minWidth: 80, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Status', field: 'status', minWidth: 150,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.statusClass(p.value)}">${p.value}</span>` },
    { headerName: 'Negative', field: 'negative_qty', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter',
      cellStyle: { fontWeight: 'bold', color: RED }, valueFormatter: p => this.num(p.value), headerTooltip: 'Sum of the warehouse / batch rows below zero' },
    { headerName: 'Where', field: 'warehouses', minWidth: 150, valueFormatter: this.pin(p => p.value ?? ''), headerTooltip: 'Warehouses with stock below zero' },
    { headerName: 'Item stock', field: 'stock', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value),
      cellStyle: (p: any) => p.node?.rowPinned ? null as any : { color: +p.value < 0 ? RED : '#333' }, headerTooltip: 'Total over all warehouses and batches' },
    { headerName: 'Short value', field: 'short_value', type: 'rightAligned', minWidth: 105, filter: 'agNumberColumnFilter', sort: 'desc',
      cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value), headerTooltip: 'Negative pieces × latest purchase cost' },
    { headerName: 'Group', field: 'item_group', minWidth: 110, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Brand', field: 'brand', minWidth: 100, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Supplier', field: 'supplier', minWidth: 140, valueFormatter: this.pin(p => p.value ?? ''), headerTooltip: 'Supplier of the latest purchase' },
    { headerName: 'Bought', field: 'bought_total', type: 'rightAligned', minWidth: 80, valueFormatter: p => this.num(p.value), headerTooltip: 'All purchases less returns' },
    { headerName: 'Sold', field: 'sold_total', type: 'rightAligned', minWidth: 75, valueFormatter: p => this.num(p.value), headerTooltip: 'All sales less returns' },
    { headerName: 'Cost', field: 'unit_cost', type: 'rightAligned', minWidth: 80, valueFormatter: this.pin(p => this.money(p.value, 2)) },
    { headerName: 'Last bought', field: 'last_buy', minWidth: 95, valueFormatter: this.pin(p => this.day(p.value) || 'never') },
    { headerName: 'Last sold', field: 'last_sale', minWidth: 90, valueFormatter: this.pin(p => this.day(p.value) || 'never') },
  ];

  private groupColCache: { [k: string]: ColDef[] } = {};
  get groupCols(): ColDef[] {
    return this.groupColCache[this.view] ??= [
      { headerName: this.viewLabel, field: 'name', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } },
      { headerName: 'Items', field: 'items', type: 'rightAligned', minWidth: 75, valueFormatter: p => this.num(p.value) },
      { headerName: 'Item negative', field: 'itemNeg', type: 'rightAligned', minWidth: 110, valueFormatter: p => this.num(p.value) },
      { headerName: 'Batch / warehouse only', field: 'batchOnly', type: 'rightAligned', minWidth: 150, valueFormatter: p => this.num(p.value) },
      { headerName: 'Negative pieces', field: 'negative_qty', type: 'rightAligned', minWidth: 120, cellStyle: { fontWeight: 'bold', color: RED }, valueFormatter: p => this.num(p.value) },
      { headerName: 'Short value', field: 'short_value', type: 'rightAligned', minWidth: 115, cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value) },
    ];
  }

  rowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  onRow(e: RowClickedEvent) { if (!e.node.rowPinned && e.data?.code) this.router.navigate(['/qbizo-items'], { queryParams: { q: e.data.code } }); }
  /** A supplier / group / brand row shows its items. */
  onGroupRow(e: RowClickedEvent) { if (e.node.rowPinned) return; this.search = e.data.name; this.view = 'items'; this.apply(); }

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
  exportCsv(grid: AgGridAngular) { grid.api.exportDataAsCsv({ fileName: 'negative-stock.csv' }); }

  // ───────── charts ─────────
  private draw() {
    if (this.show !== 'graph') return;
    const items = this.view === 'items';
    const rows = (items ? this.filtered : this.groupRows).slice(0, 15);
    this.charts['g']?.destroy();
    const el = document.getElementById('ns-graph') as HTMLCanvasElement | null;
    if (!el) return;
    this.charts['g'] = new Chart(el, {
      type: 'bar',
      data: { labels: rows.map(r => this.cut(items ? r.item : r.name, 26)), datasets: [
        { label: 'Short value', data: rows.map(r => r.short_value), backgroundColor: RED, borderRadius: 4 }] },
      options: {
        responsive: true, maintainAspectRatio: false, indexAxis: 'y',
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)} · ${this.num(rows[c.dataIndex].negative_qty)} pcs` } } },
        scales: { x: { ticks: { callback: (v: any) => '₹' + this.short(Number(v)) } }, y: { grid: { display: false } } },
      } as any,
    });
  }
  downloadChart() {
    const c = this.charts['g'];
    if (!c) return;
    const a = document.createElement('a');
    a.href = c.toBase64Image('image/png', 1);
    a.download = `negative-stock-${this.view}.png`;
    a.click();
  }

  // ───────── format ─────────
  money(v: any, dp = 0): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  num(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(0) + 'k' : String(Math.round(n)); }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: '2-digit' }); }
  cut(s: any, n: number): string { const t = String(s ?? ''); return t.length > n ? t.slice(0, n - 1) + '…' : t; }
}
