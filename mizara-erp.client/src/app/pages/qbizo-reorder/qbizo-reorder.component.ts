import { Component, OnInit } from '@angular/core';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClassParams, RowClickedEvent } from 'ag-grid-community';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

export interface ReorderGroup { supplierId: number; supplier: string; phone: string; items: any[]; outOfStock: number; amount: number; saving: number; open: boolean; total?: any[]; }

/** Quantity to order: the suggestion from the sales pace, or (no sales in the period) the quantity last bought from this supplier. */
export function reorderQty(i: any): number { return i.suggested_qty != null ? Number(i.suggested_qty) : Number(i.last_qty_here || 0); }

/** Rows (sorted by supplier on the server) → one group per supplier, the one with most out-of-stock items first. */
export function groupReorder(rows: any[]): ReorderGroup[] {
  const map = new Map<number, ReorderGroup>();
  for (const r of rows) {
    const id = Number(r.supplier_id);
    let g = map.get(id);
    if (!g) { g = { supplierId: id, supplier: r.supplier, phone: r.phone || '', items: [], outOfStock: 0, amount: 0, saving: 0, open: false }; map.set(id, g); }
    g.items.push(r);
    if (r.status === 'Out of stock') g.outOfStock++;
    g.amount += reorderQty(r) * Number(r.rate || 0);
    g.saving += reorderQty(r) * Number(r.saving_per_unit || 0);
  }
  return [...map.values()].sort((a, b) => b.outOfStock - a.outOfStock || b.items.length - a.items.length);
}

/**
 * Offline ERP > Reorder by Supplier: items out of stock, below re-order level or running out within N days at the
 * average daily sales, each under the supplier with the lowest price on its latest bill (Qbizo "supplierReorder"),
 * with the quantity to order for M days. Copy or WhatsApp the order per supplier. Same report as the mobile screen.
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
    if (!r.ok) { this.error = r.message || 'Could not load the reorder list'; this.rows = []; }
    else this.rows = r.sets?.[0] ?? [];
    this.applyFilter();
  }

  applyFilter() {
    const q = this.search.trim().toLowerCase();
    const open = new Set(this.groups.filter(g => g.open).map(g => g.supplierId));
    const rows = this.rows.filter(r => (this.status === 'All' || r.status === this.status)
      && (!q || `${r.item} ${r.code} ${r.supplier} ${r.category}`.toLowerCase().includes(q)));
    this.groups = groupReorder(rows);
    this.groups.forEach((g, i) => g.open = open.size ? open.has(g.supplierId) : (q !== '' || i < 3));
    this.groups.forEach(g => g.total = [{ item: 'Total', _total: true, order_qty: g.items.reduce((s, i) => s + reorderQty(i), 0), amount: g.amount, saving: g.saving }]);
  }

  hasStatus(s: string) { return this.rows.some(r => r.status === s); }
  get itemCount() { return this.groups.reduce((s, g) => s + g.items.length, 0); }
  get outCount() { return this.groups.reduce((s, g) => s + g.outOfStock, 0); }
  get totalAmount() { return this.groups.reduce((s, g) => s + g.amount, 0); }
  get totalSaving() { return this.groups.reduce((s, g) => s + g.saving, 0); }
  expandAll(open: boolean) { this.groups.forEach(g => g.open = open); }

  orderText(g: ReorderGroup): string {
    return [`Order for ${g.supplier}`, ...g.items.map(i => `• ${String(i.item).trim()} (${i.code}) — ${this.num(this.qty(i))} ${i.unit || 'pcs'}`)].join('\n');
  }
  async copyOrder(g: ReorderGroup) {
    try { await navigator.clipboard.writeText(this.orderText(g)); this.snack.showSuccess(`Order list for ${g.supplier} copied`); }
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

  // ───────── grid (one per supplier) ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };

  cols: ColDef[] = [
    {
      headerName: 'Item', field: 'item', minWidth: 200, flex: 2, cellStyle: { fontWeight: '600' },
      tooltipValueGetter: p => p.node?.rowPinned ? '' : `${p.data?.item} · ${p.data?.code}${p.data?.category ? ' · ' + p.data.category : ''}`,
    },
    { headerName: 'Code', field: 'code', minWidth: 80, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
    { headerName: 'Category', field: 'category', minWidth: 110, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ?? '') },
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

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
}
