import { Component, HostListener, OnDestroy, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClickedEvent } from 'ag-grid-community';
import Chart from 'chart.js/auto';
import Swal from 'sweetalert2';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

const GREEN = '#07533D', GOLD = '#CFA86E', TEAL = '#669999', RED = '#d9534f', GREY = '#9aa5a5';

type Preset = 'today' | 'yesterday' | 'week' | 'lastWeek' | 'month' | 'lastMonth' | 'year' | 'lastYear' | 'custom';

/**
 * Offline ERP > Sales Invoice Analysis (Qbizo report "salesInvoices"): every bill in the period — deleted bills too, highlighted —
 * with bill date / time, created date-time and user, status (Live / Edited / Deleted), qty, discount, total, cost, GP, payment
 * (Cash / Bank / Cash + Bank / Credit with amounts) and customer (name, mobile, address; walk-in when the bill is on the
 * General Customer / Cash account). Period presets today … last year; Summary | Table | Graph; a bill opens its lines
 * ("salesInvoiceLines", works for deleted bills). Deleted bills are never in the totals. Same report as the staff app screen.
 */
@Component({
  selector: 'app-qbizo-sales-invoices',
  templateUrl: './qbizo-sales-invoices.component.html',
  styleUrls: ['../qbizo-slow-moving/qbizo-slow-moving.component.css', './qbizo-sales-invoices.component.css']
})
export class QbizoSalesInvoicesComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  presets: { k: Preset, label: string }[] = [
    { k: 'today', label: 'Today' }, { k: 'yesterday', label: 'Yesterday' }, { k: 'week', label: 'This week' }, { k: 'lastWeek', label: 'Last week' },
    { k: 'month', label: 'This month' }, { k: 'lastMonth', label: 'Last month' }, { k: 'year', label: 'This year' }, { k: 'lastYear', label: 'Last year' }];
  preset: Preset = 'today';
  from = '';
  to = '';

  status = 'All';
  payType = 'All';
  custType = 'All';
  search = '';
  statuses = ['Live', 'Edited', 'Deleted'];
  payTypes = ['Cash', 'Bank', 'Cash + Bank', 'Credit', 'Other'];
  /** Paid-by buttons: bills and sales of each payment type (other filters applied, deleted bills not counted). */
  payStats: { k: string, n: number, total: number }[] = [];

  rows: any[] = [];
  filtered: any[] = [];
  total: any[] = [];
  live: any[] = [];         // filtered, without deleted bills
  kpi: any = {};
  view: 'summary' | 'table' | 'graph' = 'table';
  gridHeight = 520;

  sel: any = null;          // bill opened
  lines: any[] = [];
  linesLoading = false;
  linesError = '';

  private charts: { [k: string]: Chart } = {};

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.setPreset('today', false);
    this.fitGrid();
    this.qbizo.onChange(() => this.init());
    this.autoTimer = setInterval(() => this.autoTick(), 60000);
    await this.init();
  }
  ngOnDestroy(): void { clearInterval(this.autoTimer); Object.values(this.charts).forEach(c => c.destroy()); }

  // ───────── auto refresh ─────────
  // While the period reaches today and the tab is visible, read Qbizo again every minute without the loading overlay.
  updatedAt = '';
  private autoTimer: any = null;
  private busy = false;
  get autoOn(): boolean { return true && !!this.to && this.to >= this.iso(new Date()); }
  private autoTick() {
    if (!this.autoOn || this.busy || document.visibilityState !== 'visible' || !this.qbizo.available || !this.qb.configured) return;
    this.load(true);
  }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }
  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  @HostListener('window:resize') fitGrid() { this.gridHeight = Math.max(320, window.innerHeight - 330); }

  // ───────── period ─────────
  private iso(d: Date): string { return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; }
  setPreset(k: Preset, reload = true) {
    this.preset = k;
    const t = new Date(); t.setHours(0, 0, 0, 0);
    const day = (n: number) => { const d = new Date(t); d.setDate(d.getDate() + n); return d; };
    const monday = day(-((t.getDay() + 6) % 7));
    let f = t, e = t;
    switch (k) {
      case 'yesterday': f = e = day(-1); break;
      case 'week': f = monday; break;
      case 'lastWeek': f = new Date(monday); f.setDate(f.getDate() - 7); e = new Date(monday); e.setDate(e.getDate() - 1); break;
      case 'month': f = new Date(t.getFullYear(), t.getMonth(), 1); break;
      case 'lastMonth': f = new Date(t.getFullYear(), t.getMonth() - 1, 1); e = new Date(t.getFullYear(), t.getMonth(), 0); break;
      case 'year': f = new Date(t.getFullYear(), 0, 1); break;
      case 'lastYear': f = new Date(t.getFullYear() - 1, 0, 1); e = new Date(t.getFullYear() - 1, 11, 31); break;
    }
    this.from = this.iso(f); this.to = this.iso(e);
    if (reload) this.load();
  }
  customDates() { this.preset = 'custom'; this.load(); }
  get periodLabel(): string { return this.from === this.to ? this.day(this.from) : `${this.day(this.from)} – ${this.day(this.to)}`; }

  /** silent = the minute auto refresh: no loading overlay; an open bill stays open. */
  async load(silent = false) {
    if (!this.from || !this.to || this.busy) return;
    this.busy = true;
    this.loading = !silent;
    this.error = '';
    const r = await this.qbizo.report('salesInvoices', { from: this.from, to: this.to });
    this.loading = false;
    this.busy = false;
    this.updatedAt = new Date().toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    if (!r.ok) { this.error = r.message || 'Could not load the invoices'; this.rows = []; }
    else this.rows = (r.sets?.[0] ?? []).map((b: any) => ({ ...b, qty: +b.qty || 0, line_sales: +b.line_sales || 0, discount: +b.discount || 0,
      bill_discount: +b.bill_discount || 0, total: +b.total || 0, cost: +b.cost || 0, gp: +b.gp || 0, cash: +b.cash || 0, bank: +b.bank || 0,
      credit: +b.credit || 0, walkIn: !b.customer }));
    this.apply();
  }

  apply() {
    const q = this.search.trim().toLowerCase();
    const base = this.rows.filter(r => (this.status === 'All' || r.status === this.status)
      && (this.custType === 'All' || (this.custType === 'Named' ? !r.walkIn : r.walkIn))
      && (!q || `${r.bill_no} ${r.customer || ''} ${r.mobile || ''} ${r.created_by || ''} ${r.paid_by || ''} ${r.remarks || ''}`.toLowerCase().includes(q)));
    const stat = (k: string) => { const l = base.filter(r => r.status !== 'Deleted' && (k === 'All' || r.pay_type === k)); return { k, n: l.length, total: l.reduce((t, r) => t + r.total, 0) }; };
    this.payStats = ['All', ...this.payTypes].map(stat).filter(s => s.k === 'All' || s.n > 0 || s.k === this.payType);
    this.filtered = base.filter(r => this.payType === 'All' || r.pay_type === this.payType);
    this.live = this.filtered.filter(r => r.status !== 'Deleted');
    const k = this.kpi = this.calcKpi();
    this.total = this.live.length ? [{ bill_no: `Total (${k.bills} bills)`, qty: k.qty, discount: k.discount, total: k.sales, cost: k.cost, gp: k.gp,
      gp_pct: k.gp_pct, cash: k.cash, bank: k.bank, credit: k.credit, _total: true }] : [];
    setTimeout(() => this.draw(), 30);
  }
  setPay(k: string) { this.payType = k; this.apply(); }
  setView(v: 'summary' | 'table' | 'graph') { this.view = v; setTimeout(() => this.draw(), 30); }

  // ───────── KPIs (deleted bills never counted) ─────────
  private calcKpi() {
    const l = this.live, del = this.filtered.filter(r => r.status === 'Deleted'), s = (k: string) => l.reduce((t, r) => t + (+r[k] || 0), 0);
    const sales = s('total'), gp = s('gp');
    return { bills: l.length, qty: s('qty'), sales, gp, cost: s('cost'), discount: s('discount'), cash: s('cash'), bank: s('bank'), credit: s('credit'),
             gp_pct: sales ? gp * 100 / sales : 0, avg: l.length ? sales / l.length : 0, edited: l.filter(r => r.status === 'Edited').length,
             named: l.filter(r => !r.walkIn).length, discounted: l.filter(r => r.discount > 0).length,
             delCount: del.length, delValue: del.reduce((t, r) => t + r.total, 0) };
  }

  // ───────── grid ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  private pin = (f: (p: any) => string) => (p: any) => p.node?.rowPinned ? '' : f(p);
  statusClass(s: string) { return s === 'Deleted' ? 'badge-danger' : s === 'Edited' ? 'badge-warning' : 'badge-success'; }
  payClass(s: string) { return s === 'Cash' ? 'badge-success' : s === 'Bank' ? 'badge-primary' : s === 'Credit' ? 'badge-danger' : s === 'Cash + Bank' ? 'badge-info' : 'badge-secondary'; }

  cols: ColDef[] = [
    { headerName: 'Bill', field: 'bill_no', cellDataType: 'text', minWidth: 90, pinned: 'left', cellStyle: { fontWeight: '600' }, tooltipValueGetter: p => p.node?.rowPinned ? '' : 'Click to see the items' },
    { headerName: 'Date', field: 'date', minWidth: 95, valueFormatter: this.pin(p => this.day(p.value)) },
    { headerName: 'Time', field: 'time', minWidth: 70, sort: 'desc', comparator: (_a, _b, na, nb) => `${na.data?.date} ${na.data?.time}`.localeCompare(`${nb.data?.date} ${nb.data?.time}`) },
    { headerName: 'Status', field: 'status', minWidth: 90,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.statusClass(p.value)}">${p.value}</span>` },
    { headerName: 'Customer', field: 'customer', minWidth: 140, flex: 1, valueFormatter: this.pin(p => p.value || 'Walk-in'),
      cellStyle: (p: any): any => p.value ? { fontWeight: '600' } : { color: '#999' } },
    { headerName: 'Mobile', field: 'mobile', minWidth: 105, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Qty', field: 'qty', type: 'rightAligned', minWidth: 65, filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value) },
    { headerName: 'Discount', field: 'discount', type: 'rightAligned', minWidth: 90, filter: 'agNumberColumnFilter', valueFormatter: p => p.value ? this.money(p.value, 2) : '',
      cellStyle: (p: any) => p.value > 0 && !p.node?.rowPinned ? { color: '#c27c0e', fontWeight: 'bold' } : null as any },
    { headerName: 'Total', field: 'total', type: 'rightAligned', minWidth: 95, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value, 2),
      cellStyle: (p: any): any => p.node?.rowPinned ? { fontWeight: 'bold' } : { fontWeight: 'bold', color: '#A9844A' } },
    { headerName: 'GP', field: 'gp', type: 'rightAligned', minWidth: 85, filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value, 2),
      cellStyle: (p: any) => p.node?.rowPinned ? null as any : { color: p.value < 0 ? RED : GREEN, fontWeight: 'bold' } },
    { headerName: 'GP %', field: 'gp_pct', type: 'rightAligned', minWidth: 70, filter: 'agNumberColumnFilter', valueFormatter: p => p.value == null ? '' : `${(+p.value).toFixed(1)}%` },
    { headerName: 'Paid by', field: 'pay_type', minWidth: 105,
      cellRenderer: (p: any) => p.node?.rowPinned || !p.value ? '' : `<span class="badge ${this.payClass(p.value)}">${p.value}</span>`, tooltipField: 'paid_by' },
    { headerName: 'Cash', field: 'cash', type: 'rightAligned', minWidth: 85, valueFormatter: p => p.value ? this.money(p.value, 2) : '' },
    { headerName: 'Bank', field: 'bank', type: 'rightAligned', minWidth: 85, valueFormatter: p => p.value ? this.money(p.value, 2) : '', headerTooltip: 'UPI / card / bank' },
    { headerName: 'Credit', field: 'credit', type: 'rightAligned', minWidth: 80, valueFormatter: p => p.value ? this.money(p.value, 2) : '' },
    { headerName: 'Created', field: 'created', minWidth: 125, valueFormatter: this.pin(p => this.stamp(p.value)), headerTooltip: 'When the bill was keyed in' },
    { headerName: 'By', field: 'created_by', minWidth: 80, valueFormatter: this.pin(p => p.value ?? '') },
    { headerName: 'Cost', field: 'cost', type: 'rightAligned', minWidth: 85, hide: true, valueFormatter: p => this.money(p.value, 2) },
    { headerName: 'Address', field: 'address', minWidth: 140, hide: true, valueFormatter: this.pin(p => p.value ?? '') },
  ];

  rowStyle = (p: any): any => {
    if (p.node.rowPinned) return { background: TEAL, color: '#fff', fontWeight: 'bold' };
    if (p.data?.status === 'Deleted') return { background: '#fde2e1', color: '#a94442', textDecoration: 'line-through', cursor: 'pointer' };
    if (p.data?.status === 'Edited') return { background: '#fff8e1', cursor: 'pointer' };
    return { cursor: 'pointer' };
  };
  onRow(e: RowClickedEvent) { if (!e.node.rowPinned && e.data?.id) this.openBill(e.data); }
  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }
  exportCsv(grid: AgGridAngular) { grid.api.exportDataAsCsv({ fileName: `sales-invoices-${this.from}-${this.to}.csv` }); }

  // ───────── bill ─────────
  async openBill(b: any) {
    this.sel = b; this.lines = []; this.linesError = ''; this.linesLoading = true;
    const r = await this.qbizo.report('salesInvoiceLines', { id: b.id });
    if (this.sel !== b) return;
    this.linesLoading = false;
    if (!r.ok) this.linesError = r.message || 'Could not load the items';
    else this.lines = r.sets?.[0] ?? [];
  }
  closeBill() { this.sel = null; }
  @HostListener('document:keydown.escape') onEsc() { this.sel = null; }

  showInfo() {
    Swal.fire({ title: 'Sales Invoice Analysis', width: 640, confirmButtonColor: GREEN, html: `<div style="text-align:left;font-size:13px;line-height:1.6">
      <p>Every bill from Qbizo whose <b>bill date</b> is in the period. Bills keyed in after midnight may carry the previous day's date: the
      <b>Created</b> column shows when the bill was actually keyed in, and by which Qbizo user.</p>
      <p><b>Deleted</b> bills (red, struck through) are listed but never counted in the totals. <b>Edited</b> bills (yellow) were changed after
      they were made; only the latest version is listed.</p>
      <p><b>Discount</b> = item discounts + bill discount. <b>GP</b> = bill total − cost of the items (after the bill discount);
      GP % = GP ÷ bill total.</p>
      <p><b>Paid by</b>: Cash = cash payments, Bank = UPI / card / bank, Credit = left on the customer's account.
      <b>Customer</b>: the customer account chosen on the bill, with mobile and address from Qbizo; Walk-in = General Customer / Cash.</p></div>` });
  }

  // ───────── charts ─────────
  /** Bucket: hour for a single day, day up to 62 days, else month. */
  private get bucket(): 'hour' | 'day' | 'month' {
    const d = (Date.parse(this.to) - Date.parse(this.from)) / 86400000;
    return d < 1 ? 'hour' : d <= 62 ? 'day' : 'month';
  }
  get graphTitle(): string { return this.bucket === 'hour' ? 'Sales by hour' : this.bucket === 'day' ? 'Sales by day' : 'Sales by month'; }
  private draw() {
    if (this.view !== 'graph') return;
    Object.values(this.charts).forEach(c => c.destroy()); this.charts = {};
    const el = document.getElementById('si-graph') as HTMLCanvasElement | null;
    const pie = document.getElementById('si-pay') as HTMLCanvasElement | null;
    if (!el || !pie) return;
    const b = this.bucket, map = new Map<string, { sales: number, gp: number, n: number }>();
    for (const r of this.live) {
      const k = b === 'hour' ? String(r.time).slice(0, 2) : b === 'day' ? r.date : String(r.date).slice(0, 7);
      const g = map.get(k) || { sales: 0, gp: 0, n: 0 };
      g.sales += r.total; g.gp += r.gp; g.n++;
      map.set(k, g);
    }
    const keys = [...map.keys()].sort();
    const label = (k: string) => b === 'hour' ? `${k}:00` : b === 'day' ? this.day(k) : this.monthName(k);
    this.charts['g'] = new Chart(el, {
      type: 'bar',
      data: { labels: keys.map(label), datasets: [
        { label: 'Sales', data: keys.map(k => map.get(k)!.sales), backgroundColor: GREEN, borderRadius: 4 },
        { label: 'GP', data: keys.map(k => map.get(k)!.gp), backgroundColor: GOLD, borderRadius: 4 }] },
      options: {
        responsive: true, maintainAspectRatio: false,
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: {
          label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}`,
          afterBody: (it: any[]) => { const g = map.get(keys[it[0].dataIndex])!; return `${g.n} bills · GP ${g.sales ? (g.gp * 100 / g.sales).toFixed(1) : 0}%`; } } } },
        scales: { y: { ticks: { callback: (v: any) => '₹' + this.short(Number(v)) } }, x: { grid: { display: false } } },
        onClick: (_: any, els: any[]) => {
          if (!els.length || b === 'hour') return;
          const k = keys[els[0].index];
          if (b === 'day') { this.from = this.to = k; }
          else { const [y, m] = k.split('-').map(Number); this.from = `${k}-01`; this.to = this.iso(new Date(y, m, 0)); }
          this.preset = 'custom'; this.view = 'table'; this.load();
        },
      } as any,
    });
    const k = this.kpi;
    this.charts['p'] = new Chart(pie, {
      type: 'doughnut',
      data: { labels: ['Cash', 'Bank', 'Credit'], datasets: [{ data: [k.cash, k.bank, k.credit], backgroundColor: [GREEN, TEAL, RED], borderWidth: 1 }] },
      options: { responsive: true, maintainAspectRatio: false, plugins: { legend: { position: 'bottom' },
        tooltip: { callbacks: { label: (c: any) => ` ${c.label}: ${this.money(c.raw)}` } } } } as any,
    });
  }
  downloadChart() {
    const c = this.charts['g'];
    if (!c) return;
    const a = document.createElement('a');
    a.href = c.toBase64Image('image/png', 1);
    a.download = `sales-${this.from}-${this.to}.png`;
    a.click();
  }

  // ───────── format ─────────
  money(v: any, dp = 0): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : (n < 0 ? '−₹' : '₹') + Math.abs(n).toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp }); }
  num(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(0) + 'k' : String(Math.round(n)); }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  stamp(s: string): string { if (!s) return ''; const x = new Date(String(s).replace(' ', 'T')); return isNaN(x.getTime()) ? s : `${x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' })} ${String(s).slice(11, 16)}`; }
  monthName(ym: string): string { const x = new Date(ym + '-01T00:00:00'); return isNaN(x.getTime()) ? ym : x.toLocaleDateString('en-GB', { month: 'short', year: 'numeric' }); }
  pct(v: number): string { return `${(v || 0).toFixed(1)}%`; }
}
