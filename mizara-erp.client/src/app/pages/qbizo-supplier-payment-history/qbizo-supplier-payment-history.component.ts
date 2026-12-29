import { Component, OnDestroy, OnInit } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClickedEvent } from 'ag-grid-community';
import Chart from 'chart.js/auto';
import { environment } from '../../../environments/environment';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
import { SUPPLIER_FROM, supplierKey } from '../qbizo-supplier-payments/qbizo-supplier-payments.component';

const API = `${environment.serverHostAddress}/api/SupplierPayment`;
const GREEN = '#07533D', GOLD = '#CFA86E', TEAL = '#669999', GREY = '#9aa5a5';

type View = 'payments' | 'supplier' | 'month';

/**
 * Offline ERP > Supplier Payment History: every payment made to a supplier in the period, from three places —
 *  - Qbizo (report "supplierPaymentHistory": debits to Accounts Payable accounts other than purchase returns, with the cash /
 *    bank account of the same voucher),
 *  - payments entered in the ERP (SupplierPayment/getPayments, Cash or Bank),
 *  - purchase money bills (SupplierPayment/getAdvancePayments).
 * ERP rows marked "posted" are already in Qbizo, so they are hidden by default (shown greyed and not totalled when included).
 * Payments list, by supplier or by month (Table | Graph). Same report as the staff app screen (Supplier Payments → History).
 */
@Component({
  selector: 'app-qbizo-supplier-payment-history',
  templateUrl: './qbizo-supplier-payment-history.component.html',
  styleUrls: ['../qbizo-slow-moving/qbizo-slow-moving.component.css']
})
export class QbizoSupplierPaymentHistoryComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';
  warn = '';

  from = SUPPLIER_FROM;
  to = '';
  source = 'All';
  mode = 'All';
  showPosted = false;
  search = '';

  sources = ['Qbizo', 'Entered in ERP', 'Purchase money'];
  modes = ['Cash', 'Bank', 'Purchase money', 'Other'];

  rows: any[] = [];       // every payment
  filtered: any[] = [];
  total: any[] = [];
  view: View = 'payments';
  show: 'table' | 'graph' = 'table';
  groupRows: any[] = [];
  groupTotal: any[] = [];

  private charts: { [k: string]: Chart } = {};

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService, private http: HttpClient) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    const t = new Date();
    this.to = `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, '0')}-${String(t.getDate()).padStart(2, '0')}`;
    this.qbizo.onChange(() => this.init());
    await this.init();
  }
  ngOnDestroy(): void { Object.values(this.charts).forEach(c => c.destroy()); }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }
  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  private async erp(path: string): Promise<any[] | null> {
    try { return await firstValueFrom(this.http.post<any[]>(`${API}/${path}`, { shop: 0, status: '', from_date: this.from, to_date: this.to })) || []; }
    catch { return null; }
  }

  async load() {
    if (!this.from || !this.to) return;
    this.loading = true;
    this.error = ''; this.warn = '';
    const [r, entries, money] = await Promise.all([this.qbizo.report('supplierPaymentHistory', { from: this.from, to: this.to }),
                                                   this.erp('getPayments'), this.erp('getAdvancePayments')]);
    this.loading = false;
    const out: any[] = [];
    if (!r.ok) this.error = r.message || 'Could not read the payments from Qbizo';
    else for (const p of r.sets?.[0] || [])
      out.push({ date: p.date, supplier: p.supplier, source: 'Qbizo', mode: p.mode || 'Other', paid_from: p.paid_from || '',
                 ref: `${p.voucher || ''} ${p.voucher_no || ''}`.trim(), note: p.narration || '', amount: +p.amount || 0, posted: false });
    if (entries === null || money === null) this.warn = 'Some ERP payments could not be loaded: the list may be incomplete.';
    for (const e of entries || []) {
      const posted = e.spm_posted_yn === 'Y';
      out.push({ date: e.spm_date, supplier: String(e.spm_supplier_name || '').trim(), source: 'Entered in ERP', mode: e.spm_payment_mode === 'Bank' ? 'Bank' : 'Cash',
                 paid_from: e.spm_payment_mode === 'Bank' ? (e.account_name || 'Bank') : `Cash box${e.shop_name ? ' · ' + e.shop_name : ''}`,
                 ref: e.spm_reference || '', amount: +e.spm_amount || 0, posted,
                 note: [e.spm_remarks, e.created_by ? 'by ' + e.created_by : '', posted ? `posted in Qbizo${e.spm_voucher_no ? ' (' + e.spm_voucher_no + ')' : ''}` : ''].filter((x: any) => x).join(' · ') });
    }
    for (const b of money || []) {
      if (!(+b.paid_amount > 0)) continue;
      const posted = b.posted_yn === 'Y';
      out.push({ date: b.date, supplier: String(b.supplier || '').trim() || 'Supplier not named', source: 'Purchase money', mode: 'Purchase money',
                 paid_from: b.person ? `Purchase money · ${b.person}` : 'Purchase money', ref: `Bill ${b.bill_no || '-'} · #${b.advance_id}`,
                 amount: +b.paid_amount || 0, posted, note: [`bill ${this.money(b.bill_amount)}`, posted ? 'posted in Qbizo' : ''].filter(x => x).join(' · ') });
    }
    this.rows = out.sort((a, b) => String(b.date).localeCompare(String(a.date)));
    this.apply();
  }

  apply() {
    const q = this.search.trim().toLowerCase();
    this.filtered = this.rows.filter(r => (this.showPosted || !r.posted) && (this.source === 'All' || r.source === this.source)
      && (this.mode === 'All' || r.mode === this.mode)
      && (!q || `${r.supplier} ${r.ref} ${r.paid_from} ${r.note}`.toLowerCase().includes(q)));
    const n = this.counted.length;
    this.total = this.filtered.length ? [{ date: '', supplier: `Total (${n} payment${n === 1 ? '' : 's'})`, amount: this.paid }] : [];
    if (this.view !== 'payments') this.buildGroups();
    setTimeout(() => this.draw(), 30);
  }

  setView(v: View) { this.view = v; if (v !== 'payments') this.buildGroups(); setTimeout(() => this.draw(), 30); }
  setShow(s: 'table' | 'graph') { this.show = s; setTimeout(() => this.draw(), 30); }

  private buildGroups() {
    this.groupRows = this.groups(this.view);
    const s = (k: string) => this.groupRows.reduce((t, r) => t + Number(r[k] || 0), 0);
    this.groupTotal = this.groupRows.length ? [{ name: `Total (${this.groupRows.length})`, n: s('n'), cash: s('cash'), bank: s('bank'), pm: s('pm'), other: s('other'), amount: s('amount') }] : [];
  }
  /** Payments that count, totalled by supplier or by month (newest month first). */
  private groups(view: View): any[] {
    const byMonth = view === 'month';
    const map = new Map<string, any>();
    for (const r of this.counted) {
      const name = byMonth ? String(r.date).slice(0, 7) : r.supplier;
      const k = byMonth ? name : supplierKey(name);
      let g = map.get(k);
      if (!g) { g = { key: k, name: byMonth ? this.monthName(name) : name, n: 0, cash: 0, bank: 0, pm: 0, other: 0, amount: 0, last: '', suppliers: new Set() }; map.set(k, g); }
      g.n++; g.amount += r.amount;
      if (r.mode === 'Cash') g.cash += r.amount; else if (r.mode === 'Bank') g.bank += r.amount; else if (r.mode === 'Purchase money') g.pm += r.amount; else g.other += r.amount;
      if (r.date > g.last) g.last = r.date;
      g.suppliers.add(supplierKey(r.supplier));
    }
    const list = [...map.values()].map(g => ({ ...g, suppliers: g.suppliers.size }));
    return byMonth ? list.sort((a, b) => b.key.localeCompare(a.key)) : list.sort((a, b) => b.amount - a.amount);
  }

  // ───────── KPIs ─────────
  /** Rows that count: posted ERP rows are already in Qbizo. */
  get counted(): any[] { return this.filtered.filter(r => !r.posted); }
  get paid() { return this.counted.reduce((t, r) => t + r.amount, 0); }
  by(mode: string) { return this.counted.filter(r => r.mode === mode).reduce((t, r) => t + r.amount, 0); }
  from_(src: string) { return this.counted.filter(r => r.source === src).reduce((t, r) => t + r.amount, 0); }
  get supplierCount() { return new Set(this.counted.map(r => supplierKey(r.supplier))).size; }
  get postedHidden() { return this.showPosted ? 0 : this.rows.filter(r => r.posted).length; }

  // ───────── grids ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  private pin = (f: (p: any) => string) => (p: any) => p.node?.rowPinned ? '' : f(p);
  modeClass(m: string) { return m === 'Cash' ? 'badge-success' : m === 'Bank' ? 'badge-primary' : m === 'Purchase money' ? 'badge-warning' : 'badge-secondary'; }

  cols: ColDef[] = [
    { headerName: 'Date', field: 'date', minWidth: 95, sort: 'desc', valueFormatter: this.pin(p => this.day(p.value)) },
    { headerName: 'Supplier', field: 'supplier', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' }, tooltipValueGetter: p => p.node?.rowPinned ? '' : 'Click to see only this supplier' },
    { headerName: 'Amount', field: 'amount', type: 'rightAligned', minWidth: 105, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value, 2),
      cellStyle: (p: any) => p.node?.rowPinned ? null as any : p.data?.posted ? { color: '#999', textDecoration: 'line-through' } : { fontWeight: 'bold', color: '#A9844A' } },
    { headerName: 'Paid by', field: 'mode', minWidth: 110,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.modeClass(p.value)}">${this.esc(p.value)}</span>` },
    { headerName: 'Paid from', field: 'paid_from', minWidth: 140, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Entered in', field: 'source', minWidth: 115, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Reference', field: 'ref', minWidth: 130, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Note', field: 'note', minWidth: 160, flex: 1, valueFormatter: this.pin(p => p.value ?? ''), tooltipField: 'note' },
  ];

  private groupColCache: { [k: string]: ColDef[] } = {};
  get groupCols(): ColDef[] {
    return this.groupColCache[this.view] ??= [
      { headerName: this.view === 'month' ? 'Month' : 'Supplier', field: 'name', minWidth: 180, flex: 2, cellStyle: { fontWeight: '600' } },
      { headerName: 'Payments', field: 'n', type: 'rightAligned', minWidth: 90 },
      ...(this.view === 'month' ? [{ headerName: 'Suppliers', field: 'suppliers', type: 'rightAligned', minWidth: 90, valueFormatter: this.pin(p => String(p.value ?? '')) } as ColDef] : []),
      { headerName: 'Cash', field: 'cash', type: 'rightAligned', minWidth: 100, valueFormatter: p => this.money(p.value) },
      { headerName: 'Bank', field: 'bank', type: 'rightAligned', minWidth: 100, valueFormatter: p => this.money(p.value) },
      { headerName: 'Purchase money', field: 'pm', type: 'rightAligned', minWidth: 120, valueFormatter: p => this.money(p.value) },
      { headerName: 'Other', field: 'other', type: 'rightAligned', minWidth: 90, valueFormatter: p => this.money(p.value), headerTooltip: 'Journals / adjustments in Qbizo' },
      { headerName: 'Total paid', field: 'amount', type: 'rightAligned', minWidth: 115, cellStyle: { fontWeight: 'bold', color: '#A9844A' }, valueFormatter: p => this.money(p.value) },
      ...(this.view === 'supplier' ? [{ headerName: 'Last paid', field: 'last', minWidth: 100, valueFormatter: this.pin(p => this.day(p.value)) } as ColDef] : []),
    ];
  }

  rowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  /** A payment row shows only that supplier's payments. */
  onRow(e: RowClickedEvent) { if (!e.node.rowPinned && e.data?.supplier) { this.search = e.data.supplier; this.apply(); } }
  /** A supplier row lists its payments; a month row sets the period to that month. */
  onGroupRow(e: RowClickedEvent) { if (!e.node.rowPinned && e.data) this.pick(this.view, e.data); }
  private pick(view: View, g: any) {
    this.view = 'payments';
    if (view === 'month') {
      const [y, m] = String(g.key).split('-').map(Number);
      this.from = `${g.key}-01`;
      this.to = `${g.key}-${String(new Date(y, m, 0).getDate()).padStart(2, '0')}`;
      this.load();
      return;
    }
    this.search = g.name; this.apply();
  }
  clearSearch() { this.search = ''; this.apply(); }
  reset() { this.from = SUPPLIER_FROM; const t = new Date(); this.to = `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, '0')}-${String(t.getDate()).padStart(2, '0')}`; this.load(); }

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
  exportCsv(grid: AgGridAngular) { grid.api.exportDataAsCsv({ fileName: `supplier-payments-${this.from}-${this.to}.csv` }); }

  // ───────── charts ─────────
  private draw() {
    if (this.show !== 'graph') return;
    this.charts['g']?.destroy();
    const el = document.getElementById('sph-graph') as HTMLCanvasElement | null;
    if (!el) return;
    // payments and month views: totals by month (oldest first); supplier view: top 15 suppliers
    const bySupplier = this.view === 'supplier';
    const rows = bySupplier ? this.groupRows.slice(0, 15) : [...this.groups('month')].reverse();
    const ds = (label: string, k: string, color: string) => ({ label, data: rows.map(r => r[k]), backgroundColor: color, borderRadius: 3, stack: 's' });
    this.charts['g'] = new Chart(el, {
      type: 'bar',
      data: { labels: rows.map(r => this.cut(r.name, 26)), datasets: [ds('Cash', 'cash', GREEN), ds('Bank', 'bank', TEAL), ds('Purchase money', 'pm', GOLD), ds('Other', 'other', GREY)] },
      options: {
        responsive: true, maintainAspectRatio: false, indexAxis: bySupplier ? 'y' : 'x',
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { [bySupplier ? 'x' : 'y']: { stacked: true, ticks: { callback: (v: any) => '₹' + this.short(Number(v)) } },
                  [bySupplier ? 'y' : 'x']: { stacked: true, grid: { display: false } } },
        onClick: (_: any, els: any[]) => { if (!els.length) return; this.show = 'table'; this.pick(bySupplier ? 'supplier' : 'month', rows[els[0].index]); },
      } as any,
    });
  }
  downloadChart() {
    const c = this.charts['g'];
    if (!c) return;
    const a = document.createElement('a');
    a.href = c.toBase64Image('image/png', 1);
    a.download = `supplier-payments-${this.view}.png`;
    a.click();
  }

  // ───────── format ─────────
  private esc(t: any): string { return String(t ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as any)[c]); }
  money(v: any, dp = 0): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(0) + 'k' : String(Math.round(n)); }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: '2-digit' }); }
  monthName(ym: string): string { const x = new Date(ym + '-01T00:00:00'); return isNaN(x.getTime()) ? ym : x.toLocaleDateString('en-GB', { month: 'short', year: 'numeric' }); }
  cut(s: any, n: number): string { const t = String(s ?? ''); return t.length > n ? t.slice(0, n - 1) + '…' : t; }
}
