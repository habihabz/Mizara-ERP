import { Component, OnInit, ViewChild } from '@angular/core';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, GridReadyEvent, GridSizeChangedEvent, RowClassParams } from 'ag-grid-community';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { IMoneyBookService } from '../../services/imoney-book.service';
import { ShopContextService } from '../../services/shop-context.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

/**
 * Offline ERP > Cash & Bank: money in the cash box and the bank as the till (Qbizo) books it — cash and UPI / card
 * sales, returns and the expenses entered in Qbizo (report "cashBank": 1 books, 2 last 14 days, 3 latest entries) —
 * plus the money book pots of the shop (cash box, change, petty cash, savings, banks, owner's money). Same report as the mobile Cash & Bank screen.
 */
@Component({
  selector: 'app-qbizo-cash-bank',
  templateUrl: './qbizo-cash-bank.component.html',
  styleUrls: ['./qbizo-cash-bank.component.css']
})
export class QbizoCashBankComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';
  loadedAt: Date | null = null;

  books: any[] = [];
  days: any[] = [];
  entries: any[] = [];
  erpBanks: any[] = [];

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService, private moneyBook: IMoneyBookService, private shopContext: ShopContextService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.qbizo.onChange(() => this.init());
    await this.init();
  }

  private async init() {
    this.qb = await this.qbizo.status();
    this.load();
  }

  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  async load() {
    this.loading = true;
    this.error = '';
    const erp = this.shopContext.shopId
      ? firstValueFrom(this.moneyBook.getMoneyPots(this.shopContext.shopId)).catch(() => [] as any[])
      : Promise.resolve([] as any[]);
    if (this.ready) {
      const r = await this.qbizo.report('cashBank', {});
      if (r.ok) {
        this.books = r.sets?.[0] ?? [];
        this.days = r.sets?.[1] ?? [];
        this.entries = r.sets?.[2] ?? [];
        this.loadedAt = new Date();
      } else this.error = r.message || 'Could not read the till';
    }
    this.erpBanks = (await erp) as any[] || [];
    this.makeTotals();
    this.loading = false;
  }

  sum(kind: string, field: string): number {
    return this.books.filter(b => b.kind === kind).reduce((s, b) => s + Number(b[field] || 0), 0);
  }
  get total(): number { return this.sum('Cash', 'balance') + this.sum('Bank', 'balance'); }

  type(t: string): string {
    const map: any = { JournalVoucher: 'Expense / journal', SalesReturn: 'Sales return', PurchaseInvoice: 'Purchase', OpeningBalance: 'Opening entry' };
    return map[t] || String(t || '').replace(/([a-z])([A-Z])/g, '$1 $2');
  }
  money(v: any, dp = 2): string {
    const n = Number(v);
    return v == null || v === '' || isNaN(n) ? '' : (n < 0 ? '−' : '') + '₹' + Math.abs(n).toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp });
  }
  dash(v: any): string { return Number(v || 0) === 0 ? '–' : this.money(v, 0); }
  date(d: string) { if (!d) return ''; const x = new Date(String(d).substring(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  dateTime(d: string) { if (!d) return ''; const x = new Date(String(d).replace(' ', 'T')); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }) + ' ' + x.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); }
  time(d: Date) { return d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); }

  // ───────── grids ─────────
  @ViewChild('daysGrid') daysGrid?: AgGridAngular;
  @ViewChild('entryGrid') entryGrid?: AgGridAngular;
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };

  private moneyCol(headerName: string, field: string, red = false, dp = 0): ColDef {
    return {
      headerName, field, type: 'rightAligned', minWidth: 100, filter: 'agNumberColumnFilter',
      valueFormatter: p => p.node?.rowPinned ? this.money(p.value, dp) : (dp === 0 ? this.dash(p.value) : this.money(p.value, dp)),
      cellClass: p => (red && !p.node?.rowPinned && Number(p.value || 0) !== 0) ? 'text-danger' : '',
    };
  }

  dayCols: ColDef[] = [
    { headerName: 'Day', field: 'date', minWidth: 120, sort: 'desc', valueFormatter: p => p.node?.rowPinned ? 'Total' : this.date(p.value) },
    this.moneyCol('Cash in', 'cash_in'),
    this.moneyCol('Cash out', 'cash_out', true),
    this.moneyCol('Bank in', 'bank_in'),
    this.moneyCol('Bank out', 'bank_out', true),
  ];

  bankCols: ColDef[] = [
    { headerName: 'Pot', field: 'mp_name', minWidth: 140, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Type', field: 'mp_type', minWidth: 90, valueFormatter: p => p.value === 'Owner' ? 'Owed to owner' : (p.value || '') },
    this.moneyCol('Balance', 'mp_balance', false, 2),
    { headerName: 'Last movement', field: 'mp_last_date', minWidth: 120, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ? this.date(p.value) : '–') },
  ];

  entryCols: ColDef[] = [
    { headerName: 'Date', field: 'date', minWidth: 120, sort: 'desc', valueFormatter: p => p.node?.rowPinned ? 'Total' : this.dateTime(p.value) },
    { headerName: 'Book', field: 'kind', minWidth: 80 },
    { headerName: 'What', minWidth: 160, valueGetter: p => p.node?.rowPinned ? '' : (p.data?.other || this.type(p.data?.type)), cellStyle: { fontWeight: '600' } },
    {
      headerName: 'Type', minWidth: 150,
      valueGetter: p => p.node?.rowPinned ? '' : `${this.type(p.data?.type)} #${p.data?.no ?? ''}${p.data?.note ? ' · ' + p.data.note : ''}`,
    },
    {
      headerName: 'Amount', field: 'amount', type: 'rightAligned', minWidth: 110, filter: 'agNumberColumnFilter',
      valueFormatter: p => this.money(p.value),
      cellClass: p => p.node?.rowPinned ? '' : (+p.value < 0 ? 'text-danger font-weight-bold' : 'text-success font-weight-bold'),
    },
  ];

  dayTotal: any[] = [];
  bankTotal: any[] = [];
  entryTotal: any[] = [];

  /** Total rows, worked out once per load (not on every redraw). */
  private makeTotals() {
    const t: any = { date: '' };
    for (const k of ['cash_in', 'cash_out', 'bank_in', 'bank_out']) t[k] = this.days.reduce((s, d) => s + Number(d[k] || 0), 0);
    this.dayTotal = this.days.length ? [t] : [];
    const held = this.erpBanks.filter(a => a.mp_type !== 'Owner');   // money in hand and bank (owner's money is a debt)
    this.bankTotal = held.length > 1
      ? [{ mp_name: 'In hand & bank', mp_balance: held.reduce((s, a) => s + Number(a.mp_balance || 0), 0) }] : [];
    this.entryTotal = this.entries.length ? [{ date: '', amount: this.entries.reduce((s, e) => s + Number(e.amount || 0), 0) }] : [];
  }

  getRowStyle = (p: RowClassParams): any =>
    p.node.rowPinned ? { background: '#669999', color: '#fff', fontWeight: 'bold' } : undefined;

  fit(e: GridReadyEvent | GridSizeChangedEvent) { setTimeout(() => e.api.sizeColumnsToFit(), 0); }

  exportGrid(grid: AgGridAngular | undefined, name: string) {
    grid?.api?.exportDataAsExcel({ fileName: `${name}-${new Date().toISOString().substring(0, 10)}.xlsx` });
  }
}
