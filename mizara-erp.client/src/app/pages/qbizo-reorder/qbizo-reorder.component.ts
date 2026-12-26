import { Component, OnInit } from '@angular/core';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClassParams, RowClickedEvent } from 'ag-grid-community';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
declare var $: any;

export type ReorderBy = 'supplier' | 'group' | 'brand';
export interface ReorderGroup { key: string; supplier: string; phone: string; items: any[]; outOfStock: number; amount: number; saving: number; open: boolean; total?: any[]; }

/** Quantity to order: the suggestion from the sales pace, or (no sales in the period) the quantity last bought from this supplier. */
export function reorderQty(i: any): number { return i.suggested_qty != null ? Number(i.suggested_qty) : Number(i.last_qty_here || 0); }

/** Name of the group a row falls in: its cheapest supplier, its item group or its brand. */
export function reorderKey(r: any, by: ReorderBy): string {
  if (by === 'group') return String(r.item_group || '').trim() || 'No group';
  if (by === 'brand') return String(r.brand || '').trim() || 'GENERAL';
  return String(r.supplier ?? '');
}

/** Rows → one panel per supplier (default), item group or brand; the one with most out-of-stock items first. */
export function groupReorder(rows: any[], by: ReorderBy = 'supplier'): ReorderGroup[] {
  const map = new Map<string, ReorderGroup>();
  for (const r of rows) {
    const key = by === 'supplier' ? 'S' + r.supplier_id : reorderKey(r, by).toUpperCase();
    let g = map.get(key);
    if (!g) { g = { key, supplier: reorderKey(r, by), phone: by === 'supplier' ? (r.phone || '') : '', items: [], outOfStock: 0, amount: 0, saving: 0, open: false }; map.set(key, g); }
    g.items.push(r);
    if (r.status === 'Out of stock') g.outOfStock++;
    g.amount += reorderQty(r) * Number(r.rate || 0);
    g.saving += reorderQty(r) * Number(r.saving_per_unit || 0);
  }
  return [...map.values()].sort((a, b) => b.outOfStock - a.outOfStock || b.items.length - a.items.length || a.supplier.localeCompare(b.supplier));
}

/**
 * Offline ERP > Reorder by Supplier (tabs: by supplier / by item group / by brand / design series): items out of stock, below re-order level or running out within N days at the
 * average daily sales, each under the supplier with the lowest price on its latest bill (Qbizo "supplierReorder"),
 * with the quantity to order for M days. Copy or WhatsApp the order per supplier. Same report as the mobile screen.
 * Design series (set 2): numbered designs such as "SS NECKLACE 1, 2, 3"; one-off designs (bought on one bill) are not
 * in the item list, their series shows designs, pieces bought / sold / in stock and the pieces to buy. Set 3 = designs.
 */
@Component({
  selector: 'app-qbizo-reorder',
  templateUrl: './qbizo-reorder.component.html',
  styleUrls: ['./qbizo-reorder.component.css']
})
export class QbizoReorderComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  days = 30; within = 15; cover = 30;
  status = 'All';
  search = '';
  rows: any[] = [];
  groups: ReorderGroup[] = [];
  view: ReorderBy | 'series' = 'supplier';
  series: any[] = [];          // set 2
  designs: any[] = [];         // set 3
  seriesShow = 'all';          // all = every series (default), need = out of stock / running out / few left
  seriesRows: any[] = [];
  seriesTotal: any[] = [];
  openSeries: any = null;
  openDesigns: any[] = [];
  qty = reorderQty;

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService, private snack: SnackBarService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.qbizo.onChange(() => this.init());
    await this.init();
  }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }

  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  async load() {
    this.loading = true;
    this.error = '';
    const r = await this.qbizo.report('supplierReorder', { days: this.days, within: this.within, cover: this.cover });
    this.loading = false;
    if (!r.ok) { this.error = r.message || 'Could not load the reorder list'; this.rows = []; this.series = []; this.designs = []; }
    else { this.rows = r.sets?.[0] ?? []; this.series = r.sets?.[1] ?? []; this.designs = r.sets?.[2] ?? []; }
    this.applyFilter();
  }

  applyFilter() {
    const q = this.search.trim().toLowerCase();
    const by: ReorderBy = this.view === 'series' ? 'supplier' : this.view;
    const open = this.groupedBy === by ? new Set(this.groups.filter(g => g.open).map(g => g.key)) : new Set<string>();
    this.groupedBy = by;
    const rows = this.rows.filter(r => (this.status === 'All' || r.status === this.status)
      && (!q || `${r.item} ${r.code} ${r.supplier} ${r.category} ${r.item_group} ${r.brand}`.toLowerCase().includes(q)));
    this.groups = groupReorder(rows, by);
    this.groups.forEach((g, i) => g.open = open.size ? open.has(g.key) : (q !== '' || i < 3));
    this.groups.forEach(g => g.total = [{ item: 'Total', _total: true, order_qty: g.items.reduce((s, i) => s + reorderQty(i), 0), amount: g.amount, saving: g.saving }]);
    this.seriesRows = this.series.filter(s => (this.seriesShow === 'all' || s.status)
      && (!q || `${s.series} ${s.category} ${s.item_group} ${s.supplier}`.toLowerCase().includes(q)));
    const sum = (k: string) => this.seriesRows.reduce((t, s) => t + Number(s[k] || 0), 0);
    this.seriesTotal = this.seriesRows.length ? [{ series: `Total (${this.seriesRows.length})`, designs: sum('designs'), designs_in_stock: sum('designs_in_stock'),
      bought: sum('bought'), sold_all: sum('sold_all'), stock: sum('stock'), sold: sum('sold'), suggested_qty: sum('suggested_qty') }] : [];
  }

  private groupedBy: ReorderBy = 'supplier';

  /** Switches tab; the item tabs regroup the same rows. */
  setView(v: ReorderBy | 'series') { this.view = v; if (v !== 'series') this.applyFilter(); }
  get byWord(): string { return this.view === 'group' ? 'groups' : this.view === 'brand' ? 'brands' : 'suppliers'; }

  get seriesNeed() { return this.series.filter(s => s.status).length; }
  get seriesOut() { return this.series.filter(s => s.status === 'Out of stock').length; }

  /** Opens the designs of a series in the modal. */
  showDesigns(s: any) {
    this.openSeries = s;
    this.openDesigns = this.designs.filter(d => d.series === s.series);
    $('#roSeriesModal').modal('show');
  }
  openDesign(d: any) { $('#roSeriesModal').modal('hide'); this.router.navigate(['/qbizo-items'], { queryParams: { q: d.code } }); }

  seriesText(rows: any[]): string {
    return ['Design series to buy', ...rows.map(s => `• ${s.series} — ${s.suggested_qty != null ? this.num(s.suggested_qty) + ' pcs' : 'new designs'}`
      + ` (${this.num(s.stock)} left of ${this.num(s.bought)}, ${this.num(s.sold)} sold in ${this.days} days)`)].join('\n');
  }
  async copySeries() {
    try { await navigator.clipboard.writeText(this.seriesText(this.seriesRows)); this.snack.showSuccess('Series list copied'); }
    catch { this.snack.showError('Could not copy'); }
  }
  seriesClass(s: string) { return s === 'Out of stock' ? 'badge-danger' : s === 'Running out' ? 'badge-warning' : s === 'Few left' ? 'badge-info' : 'badge-light'; }
  pct(a: any, b: any): string { const x = Number(a), y = Number(b); return y > 0 ? Math.round(x * 100 / y) + '%' : ''; }

  hasStatus(s: string) { return this.rows.some(r => r.status === s); }
  get itemCount() { return this.groups.reduce((s, g) => s + g.items.length, 0); }
  get outCount() { return this.groups.reduce((s, g) => s + g.outOfStock, 0); }
  get totalAmount() { return this.groups.reduce((s, g) => s + g.amount, 0); }
  get totalSaving() { return this.groups.reduce((s, g) => s + g.saving, 0); }
  expandAll(open: boolean) { this.groups.forEach(g => g.open = open); }

  orderText(g: ReorderGroup): string {
    const bySupplier = this.view === 'supplier';
    return [bySupplier ? `Order for ${g.supplier}` : `To reorder — ${g.supplier}`, ...g.items.map(i => `• ${String(i.item).trim()} (${i.code}) — ${this.num(this.qty(i))} ${i.unit || 'pcs'}`
      + (bySupplier ? '' : ` · ${String(i.supplier ?? '').trim()}`))].join('\n');
  }
  async copyOrder(g: ReorderGroup) {
    try { await navigator.clipboard.writeText(this.orderText(g)); this.snack.showSuccess(`List for ${g.supplier} copied`); }
    catch { this.snack.showError('Could not copy — select the rows and copy them instead'); }
  }
  whatsapp(g: ReorderGroup) {
    const d = String(g.phone).replace(/[^0-9]/g, '');
    window.open(`https://wa.me/${d.length === 10 ? '91' + d : d}?text=${encodeURIComponent(this.orderText(g))}`, '_blank');
  }
  openItem(i: any) { this.router.navigate(['/qbizo-items'], { queryParams: { q: i.code } }); }

  statusClass(s: string) { return s === 'Out of stock' ? 'badge-danger' : s === 'Running out' ? 'badge-warning' : 'badge-info'; }
  money(v: any, dp = 2): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  num(v: any): string { const n = Number(v); return v == null || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 3 }); }
  date(d: string) { if (!d) return ''; const x = new Date(String(d).substring(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }); }

  // ───────── grid (one per supplier / group / brand) ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };

  private colCache: { [k: string]: ColDef[] } = {};
  /** Columns of the item tabs: the supplier tab hides nothing; group and brand add the supplier and hide their own column. */
  get cols(): ColDef[] {
    const v = this.view === 'series' ? 'supplier' : this.view;
    return this.colCache[v] ??= this.baseCols.filter(c => !(v === 'group' && c.field === 'item_group') && !(v === 'brand' && c.field === 'brand'))
      .flatMap(c => c.field === 'category' && v !== 'supplier' ? [c, this.supplierCol] : [c]);
  }

  private plain = (p: any) => p.node?.rowPinned ? '' : (p.value ?? '');
  private supplierCol: ColDef = { headerName: 'Supplier', field: 'supplier', minWidth: 130, valueFormatter: this.plain, headerTooltip: 'Cheapest supplier on the latest bill' };

  private baseCols: ColDef[] = [
    {
      headerName: 'Item', field: 'item', minWidth: 200, flex: 2, cellStyle: { fontWeight: '600' },
      tooltipValueGetter: p => p.node?.rowPinned ? '' : `${p.data?.item} · ${p.data?.code}${p.data?.category ? ' · ' + p.data.category : ''}`,
    },
    { headerName: 'Code', field: 'code', minWidth: 80, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
    { headerName: 'Category', field: 'category', minWidth: 110, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
    { headerName: 'Group', field: 'item_group', minWidth: 110, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
    { headerName: 'Brand', field: 'brand', minWidth: 100, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
    {
      headerName: 'Status', field: 'status', minWidth: 120,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.statusClass(p.value)}">${p.value}</span>`,
    },
    {
      headerName: 'Stock', field: 'stock', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter',
      valueFormatter: p => p.node?.rowPinned ? '' : `${this.num(p.value)} ${p.data?.unit || ''}`.trim(),
    },
    {
      headerName: 'Sells / day', field: 'avg_daily', type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter',
      valueFormatter: p => p.node?.rowPinned ? '' : (+p.value > 0 ? this.num(p.value) : 'no sales'),
      tooltipValueGetter: p => p.node?.rowPinned || +p.value > 0 ? '' : `No sales in the last ${this.days} days`,
    },
    {
      headerName: 'Lasts', field: 'days_left', type: 'rightAligned', minWidth: 80, filter: 'agNumberColumnFilter',
      valueFormatter: p => p.node?.rowPinned ? '' : (p.value != null && +p.data?.stock > 0 ? `${this.num(p.value)} d` : '–'),
    },
    {
      headerName: 'Order qty', colId: 'order_qty', type: 'rightAligned', minWidth: 95, filter: 'agNumberColumnFilter', cellStyle: { fontWeight: 'bold' },
      valueGetter: p => p.node?.rowPinned ? p.data?.order_qty : this.qty(p.data),
      valueFormatter: p => this.num(p.value),
      tooltipValueGetter: p => !p.node?.rowPinned && p.data?.suggested_qty == null ? 'No recent sales: the quantity last bought from this supplier' : '',
    },
    {
      headerName: 'Rate', field: 'rate', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter',
      valueFormatter: p => p.node?.rowPinned ? '' : this.money(p.value),
    },
    { headerName: 'Bill date', field: 'rate_date', minWidth: 95, valueFormatter: p => p.node?.rowPinned ? '' : this.date(p.value) },
    {
      headerName: 'Amount', colId: 'amount', type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter', cellStyle: { fontWeight: 'bold' },
      valueGetter: p => p.node?.rowPinned ? p.data?.amount : this.qty(p.data) * Number(p.data?.rate || 0),
      valueFormatter: p => this.money(p.value),
    },
    {
      headerName: 'Suppliers', colId: 'suppliers', minWidth: 140, flex: 1,
      valueGetter: p => {
        if (p.node?.rowPinned) return +p.data?.saving > 0 ? `saves ${this.money(p.data.saving, 0)}` : '';
        return +p.data?.suppliers > 1 ? `cheapest of ${p.data.suppliers}` + (+p.data.saving_per_unit > 0 ? ` · saves ${this.money(p.data.saving_per_unit)} each` : '') : 'only supplier';
      },
      cellClass: p => p.node?.rowPinned ? '' : (+p.data?.saving_per_unit > 0 ? 'text-success' : 'text-muted'),
      tooltipValueGetter: p => !p.node?.rowPinned && +p.data?.saving_per_unit > 0
        ? `Last bought from ${p.data.last_supplier} at ${this.money(p.data.last_rate)}` : '',
    },
    { headerName: 'Last sold', field: 'last_sale', minWidth: 90, valueFormatter: p => p.node?.rowPinned ? '' : this.date(p.value) },
  ];

  getRowStyle = (p: RowClassParams): any =>
    p.node.rowPinned ? { background: '#669999', color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };

  onRow(e: RowClickedEvent) { if (!e.node.rowPinned) this.openItem(e.data); }

  // ───────── design series grid ─────────
  seriesCols: ColDef[] = [
    { headerName: 'Series', field: 'series', minWidth: 170, flex: 2, pinned: 'left', cellStyle: { fontWeight: '600' },
      tooltipValueGetter: p => p.node?.rowPinned ? '' : 'Click to see the designs' },
    { headerName: 'Category', field: 'category', minWidth: 110, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
    { headerName: 'Status', field: 'status', minWidth: 110,
      cellRenderer: (p: any) => p.node?.rowPinned ? '' : `<span class="badge ${this.seriesClass(p.value)}">${p.value || 'OK'}</span>` },
    { headerName: 'Designs', colId: 'designs', type: 'rightAligned', minWidth: 95, filter: 'agNumberColumnFilter',
      valueGetter: p => Number(p.data?.designs_in_stock || 0), valueFormatter: p => `${this.num(p.data?.designs_in_stock)} / ${this.num(p.data?.designs)}`,
      headerTooltip: 'Designs with stock / all designs of the series' },
    { headerName: 'Bought', field: 'bought', type: 'rightAligned', minWidth: 80, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value), headerTooltip: 'Pieces bought in all' },
    { headerName: 'Sold', field: 'sold_all', type: 'rightAligned', minWidth: 75, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value), headerTooltip: 'Pieces sold in all' },
    { headerName: 'In stock', field: 'stock', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', cellStyle: { fontWeight: 'bold' },
      valueFormatter: p => this.num(p.value), headerTooltip: 'Pieces still in the shop (pending)' },
    { headerName: '% sold', colId: 'pct', type: 'rightAligned', minWidth: 75,
      valueGetter: p => Number(p.data?.bought) > 0 ? Number(p.data?.sold_all) / Number(p.data?.bought) : 0, valueFormatter: p => this.pct(p.data?.sold_all, p.data?.bought) },
    { headerName: 'Sold (period)', field: 'sold', type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value),
      headerTooltip: 'Pieces sold in the chosen sales period' },
    { headerName: 'Lasts', field: 'days_left', type: 'rightAligned', minWidth: 75,
      valueFormatter: p => p.node?.rowPinned ? '' : (p.value != null && +p.data?.stock > 0 ? `${this.num(p.value)} d` : '–') },
    { headerName: 'Buy', field: 'suggested_qty', type: 'rightAligned', minWidth: 70, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => this.num(p.value),
      headerTooltip: 'Pieces to buy (new designs) for the chosen days at the current sales pace' },
    { headerName: 'Avg cost', field: 'avg_rate', type: 'rightAligned', minWidth: 85, valueFormatter: p => p.node?.rowPinned ? '' : this.money(p.value) },
    { headerName: 'Last bought', field: 'last_purchase', minWidth: 95, valueFormatter: p => p.node?.rowPinned ? '' : this.date(p.value) },
    { headerName: 'Supplier', field: 'supplier', minWidth: 130, flex: 1, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? ''),
      headerTooltip: 'Supplier of the latest purchase of this series' },
    { headerName: 'Last sold', field: 'last_sale', minWidth: 90, valueFormatter: p => p.node?.rowPinned ? '' : this.date(p.value) },
  ];

  onSeriesRow(e: RowClickedEvent) { if (!e.node.rowPinned) this.showDesigns(e.data); }

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
}
