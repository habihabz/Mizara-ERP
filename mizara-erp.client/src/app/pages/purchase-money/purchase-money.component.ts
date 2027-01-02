import { AfterViewInit, Component, HostListener, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { forkJoin, Subscription } from 'rxjs';
import { ColDef, DomLayoutType, RowClassParams } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { endOfMonth, format, startOfMonth } from 'date-fns';
import Swal from 'sweetalert2';
import { PurchaseAdvance, PurchaseAdvanceBill, PurchaseAdvanceFilter, PurchaseJournalLine } from '../../models/purchase-advance.model';
import { Expense } from '../../models/expense.model';
import { BankAccount } from '../../models/bank-account.model';
import { MasterData } from '../../models/master.data.model';
import { RequestParms } from '../../models/requestParms';
import { Shop } from '../../models/shop.model';
import { Supplier } from '../../models/supplier.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { DateRange } from '../../directives/date-range.directive';
import { IuserService } from '../../services/iuser.service';
import { BillFileResult, IPurchaseAdvanceService } from '../../services/ipurchase-advance.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { IMasterDataService } from '../../services/imaster.data.service';
import { ISupplierService } from '../../services/isupplier.service';
import { QbizoService } from '../../services/qbizo.service';
import { IShopService } from '../../services/ishop.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IMoneyBookService } from '../../services/imoney-book.service';
import { MoneyPot, NoteCount, CASH_POT_TYPES } from '../../models/money-book.model';
import { DENOMINATIONS } from '../../models/daily-cash.model';
import { ActionRendererComponent } from '../../directives/action.renderer';
declare var $: any;

/**
 * Purchase Money — cash and / or bank money taken to go and buy stock.
 * Taken      : cash drawer and bank account go down on the date taken.
 * Bills      : supplier bills paid out of the money (bill amount, paid amount, bill copy).
 * Trip costs : travel / food … saved as Expenses with payment mode 'Purchase' (not deducted from the drawer again).
 * Settled    : bills paid + trip expenses + balance returned to cash + to bank = money taken;
 *              returned money goes back into the drawer / account on the settle date (Daily Cash + Bank Ledger).
 */
@Component({
  selector: 'app-purchase-money',
  templateUrl: './purchase-money.component.html',
  styleUrls: ['./purchase-money.component.css']
})
export class PurchaseMoneyComponent implements OnInit, AfterViewInit, OnDestroy {
  pageLink: string = 'purchase-money';
  domLayout: DomLayoutType = 'autoHeight';
  readonly fileAccept = '.pdf,.jpg,.jpeg,.png,.webp';

  rows: PurchaseAdvance[] = [];
  filter: PurchaseAdvanceFilter = new PurchaseAdvanceFilter();
  pa: PurchaseAdvance = new PurchaseAdvance();
  bills: PurchaseAdvanceBill[] = [];
  trip: Expense[] = [];
  settle = false;

  shops: Shop[] = [];
  suppliers: Supplier[] = [];
  categories: MasterData[] = [];
  accounts: BankAccount[] = [];
  currentUser: User = new User();
  subscription: Subscription = new Subscription();

  outstanding = 0;
  openCount = 0;
  takenCash = 0;
  takenBank = 0;
  purchased = 0;
  tripTotalAll = 0;
  returned = 0;
  unpostedCount = 0;
  pinnedBottomRowData: any[] = [];

  // Autosave state
  autosaveState: 'idle' | 'local' | 'saving' | 'server' = 'idle';
  autosaveNote = '';                 // why the server autosave is waiting (e.g. a missing field)
  autosaveTime: Date | null = null;
  restoredAt: string | null = null;  // set when unsaved device changes were brought back
  autosaving = false;
  private manualSaving = false;
  private autosaveTimer: any = null;
  private lastSnap = '';
  private serverSnap = '';
  private serverDue = 0;
  private serverSettled = false;
  private savedSinceOpen = false;

  // Ledger entry recommendation
  jPa: PurchaseAdvance = new PurchaseAdvance();
  journal: PurchaseJournalLine[] = [];
  journalView: 'Consolidated' | 'Detailed' = 'Consolidated';
  postVoucherNo = '';
  postDate: string | null = null;

  @ViewChild('paGrid') paGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private ipaService: IPurchaseAdvanceService,
    private ibankAccountService: IBankAccountService,
    private imasterDataService: IMasterDataService,
    private isupplierService: ISupplierService,
    private ishopService: IShopService,
    private imoneyBook: IMoneyBookService,
    private qbizo: QbizoService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Date", field: "pa_date", pinned: 'left', valueFormatter: (p) => p.node?.rowPinned ? 'Total' : this.fmtDate(p.value) },
    {
      headerName: "Status", field: "pa_status",
      cellStyle: (p) => p.node.rowPinned ? null : { color: p.value === 'Settled' ? '#28a745' : '#d58512', fontWeight: 'bold' },
      valueFormatter: (p) => p.node?.rowPinned ? '' : (p.value === 'Open' ? 'Money out' : 'Settled')
    },
    { headerName: "Shop", field: "pa_shop_name" },
    { headerName: "Taken By", field: "pa_person" },
    { headerName: "Purpose", field: "pa_purpose", cellStyle: { fontWeight: 'bold' } },
    { headerName: "Cash Taken", field: "pa_cash_taken", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#c82333') },
    { headerName: "Bank Taken", field: "pa_bank_taken", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#c82333') },
    { headerName: "From Account", field: "pa_bank_account_name" },
    { headerName: "Total Taken", field: "pa_total_taken", valueFormatter: (p) => this.money(p.value), cellStyle: this.amountStyle('#2A3F54') },
    { headerName: "Bills", field: "pa_bill_count", cellStyle: { textAlign: 'center' }, valueFormatter: (p) => p.value ? String(p.value) : '' },
    { headerName: "Suppliers", field: "pa_bill_suppliers" },
    { headerName: "Bill Amount", field: "pa_bills_amount", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#2A3F54') },
    { headerName: "Bills Paid", field: "pa_bills_paid", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#2A3F54') },
    { headerName: "Travel / Food", field: "pa_expense_total", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#a07c12') },
    { headerName: "Balance", field: "pa_balance", valueFormatter: (p) => this.money(p.value), cellStyle: this.amountStyle('#3a87ad') },
    { headerName: "Settled On", field: "pa_settle_date", valueFormatter: (p) => this.fmtDate(p.value) },
    { headerName: "Returned to Cash", field: "pa_cash_returned", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#1e7e34') },
    { headerName: "Returned to Bank", field: "pa_bank_returned", valueFormatter: (p) => this.money(p.value, true), cellStyle: this.amountStyle('#1e7e34') },
    { headerName: "Return Account", field: "pa_return_account_name" },
    {
      headerName: "Ledger", field: "pa_voucher_no",
      valueGetter: (p) => p.node?.rowPinned ? '' : p.data.pa_posted_yn === 'Y' ? `Posted · ${p.data.pa_voucher_no}`
        : p.data.pa_status === 'Settled' ? 'To post' : '',
      cellStyle: (p) => p.node.rowPinned ? null : { color: p.data.pa_posted_yn === 'Y' ? '#28a745' : '#c82333', fontWeight: 'bold' }
    },
    { headerName: "Remarks", field: "pa_remarks" },
    { headerName: "Recorded By", field: "pa_cre_by_name" },
    {
      headerName: 'Ledger Entry', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Ledger Entry', action: 'onLedger', cssClass: 'btn btn-primary', icon: 'fa fa-book',
        onLedger: (data: any) => this.openLedger(data.pa_id),
        disable: (data: any) => data?.pa_status !== 'Settled'
      }
    },
    {
      headerName: 'Settle', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Settle', action: 'onSettle', cssClass: 'btn btn-success', icon: 'fa fa-check',
        onSettle: (data: any) => this.onSettle(data),
        disable: (data: any) => data?.pa_status === 'Settled'
      }
    },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Bills / Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit',
        onEdit: (data: any) => this.onEdit(data)
      }
    },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger', icon: 'fa fa-trash',
        onDelete: (data: any) => this.onDelete(data)
      }
    },
  ];

  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true };

  getRowStyle = (p: RowClassParams): any => {
    if (p.node.rowPinned) return { background: '#669999', color: '#fff', fontWeight: 'bold' };
    if (p.data?.pa_status === 'Open') return { background: '#fff8ec' };
    return undefined;
  };

  ngOnInit(): void {
    const now = new Date();
    this.filter.from_date = format(startOfMonth(now), 'yyyy-MM-dd');
    this.filter.to_date = format(endOfMonth(now), 'yyyy-MM-dd');
    this.load();
    this.subscription.add(this.ipaService.refresh$.subscribe(() => this.load()));

    this.ishopService.getShops().subscribe(
      (data: Shop[]) => this.shops = data.filter(s => s.s_active_yn === 'Y'),
      (error: any) => this.log('getShops', error)
    );
    this.isupplierService.getSuppliers().subscribe(
      (data: Supplier[]) => this.suppliers = data.filter(s => s.s_active_yn !== 'N'),
      (error: any) => this.log('getSuppliers', error)
    );
    const parms = new RequestParms();
    parms.type = 'Expense Category';
    this.imasterDataService.getMasterDatasByType(parms).subscribe(
      (data: MasterData[]) => this.categories = data.filter(c => c.md_active_yn !== 'N'),
      (error: any) => this.log('getMasterDatasByType', error)
    );
    this.loadAccounts();
    this.imoneyBook.getMoneyPots(0).subscribe(
      (data: MoneyPot[]) => this.pots = data,
      (error: any) => this.log('getMoneyPots', error)
    );
    this.loadQbizoSuppliers();
  }

  // ─── Bill supplier = a Qbizo supplier (Accounts Payable account) when Qbizo can be reached ──
  /** Qbizo supplier names; null = Qbizo not reachable (network issue / no access): the name is typed freely. */
  qbizoSuppliers: string[] | null = null;
  qbizoLoading = false;
  /** Supplier names already on the entry when it was opened (kept even if not in Qbizo). */
  private openedSuppliers = new Set<string>();
  private supplierKey(s: string | null | undefined): string { return String(s || '').trim().toLowerCase().replace(/\s+/g, ' '); }
  async loadQbizoSuppliers(): Promise<void> {
    if (this.qbizoLoading) return;
    this.qbizoLoading = true;
    try {
      const r = await this.qbizo.report('supplierNames', {});
      const rows = r.ok ? (r.sets?.[0] || []) : [];
      this.qbizoSuppliers = r.ok && rows.length ? rows.map((x: any) => String(x.supplier || '').trim()).filter((x: string) => x) : null;
    } catch { this.qbizoSuppliers = null; }
    this.qbizoLoading = false;
  }
  /** The Qbizo spelling of a typed name, or null when it is not a Qbizo supplier. */
  qbizoSupplier(name: string | null | undefined): string | null {
    const k = this.supplierKey(name);
    return k ? (this.qbizoSuppliers || []).find(s => this.supplierKey(s) === k) ?? null : null;
  }
  /** True when the bill's supplier must be picked from Qbizo but is not on its list. */
  supplierNotInQbizo(b: PurchaseAdvanceBill): boolean {
    return !!this.qbizoSuppliers && !!b.pab_supplier_name?.trim() && !this.qbizoSupplier(b.pab_supplier_name)
      && !this.openedSuppliers.has(this.supplierKey(b.pab_supplier_name));
  }
  onSupplierBlur(b: PurchaseAdvanceBill): void {
    const q = this.qbizoSupplier(b.pab_supplier_name);
    if (q) b.pab_supplier_name = q;
  }

  // ─── Money book pots: where the cash comes from / goes back to ──
  pots: MoneyPot[] = [];
  /** Cash pots of the shop other than the cash box (change, petty cash, savings box, owner's money). */
  get otherCashPots(): MoneyPot[] {
    return this.pots.filter(p => p.mp_shop === this.pa.pa_shop && p.mp_type !== 'Bank' && p.mp_type !== 'Cash'
      && (p.mp_active_yn !== 'N' || p.mp_id === this.pa.pa_pot || p.mp_id === this.pa.pa_return_pot));
  }
  /** Purchase cash is taken from the shop's Savings box by default. */
  savingsPotOf(shop: number): number | null {
    return this.pots.find(p => p.mp_shop === shop && p.mp_type === 'Savings' && p.mp_active_yn !== 'N')?.mp_id ?? null;
  }
  get cashBoxPot(): MoneyPot | undefined { return this.pots.find(p => p.mp_shop === this.pa.pa_shop && p.mp_type === 'Cash'); }
  potName(id: number | null): string { return id ? (this.pots.find(p => p.mp_id === id)?.mp_name || 'Pot') : 'Cash box'; }

  // ─── Extra cash taken from other pots (part of pa_cash_taken) ──
  extras: { p: number | null; a: number | null }[] = [];
  mainCash: number | null = null;   // cash from the main pot; pa_cash_taken = main + extras
  get extraTotal(): number { return this.round(this.extras.reduce((s, x) => s + (x.a || 0), 0)); }
  /** Pots extra money can come from: every cash pot of the shop (owner's money too) except the main one. */
  get extraPots(): MoneyPot[] {
    const main = this.pa.pa_pot || this.cashBoxPot?.mp_id;
    return this.pots.filter(p => p.mp_shop === this.pa.pa_shop && p.mp_type !== 'Bank' && p.mp_id !== main
      && (p.mp_active_yn !== 'N' || this.extras.some(x => x.p === p.mp_id)));
  }
  private loadExtras(): void {
    let list: { p: number; a: number }[] = [];
    try { list = this.pa.pa_extra_pots ? JSON.parse(this.pa.pa_extra_pots) : []; } catch { list = []; }
    this.extras = list.map(x => ({ p: +x.p, a: +x.a }));
    this.mainCash = this.pa.pa_cash_taken != null ? this.round((this.pa.pa_cash_taken || 0) - this.extraTotal) : null;
  }
  applyCash(): void {
    this.pa.pa_cash_taken = this.round((this.mainCash || 0) + this.extraTotal);
    this.pa.pa_extra_pots = JSON.stringify(this.extras.filter(x => x.p && (x.a || 0) > 0).map(x => ({ p: x.p, a: x.a })));
  }
  addExtra(): void { this.extras.push({ p: null, a: null }); }
  removeExtra(i: number): void { this.extras.splice(i, 1); this.applyCash(); }

  // ─── Count by notes: notes taken out of the main pot / put back in the return pot ──
  notesFor: 'take' | 'ret' | null = null;
  noteRows: NoteCount[] = [];
  potNotes: { mp_id: number; t: string; d: number; c: number }[] = [];
  get takePotId(): number | undefined { return this.pa.pa_pot || this.cashBoxPot?.mp_id; }
  get retPotId(): number | undefined { return this.pa.pa_return_pot || this.pa.pa_pot || this.cashBoxPot?.mp_id; }
  isCashPotId(id: number | null | undefined): boolean {
    const p = this.pots.find(x => x.mp_id === id);
    return !!p && CASH_POT_TYPES.includes(p.mp_type);
  }
  private parseNotes(json: string | null | undefined): NoteCount[] {
    let saved: NoteCount[] = [];
    try { saved = json ? JSON.parse(json) : []; } catch { saved = []; }
    return DENOMINATIONS.map(x => ({ t: x.t, d: x.d, c: saved.find(s => s.t === x.t && +s.d === x.d)?.c ?? null }));
  }
  notesTotalOf(json: string | null | undefined): number { return this.parseNotes(json).reduce((s, r) => s + (r.c || 0) * r.d, 0); }
  hasNotes(json: string | null | undefined): boolean { return this.parseNotes(json).some(r => (r.c || 0) > 0); }
  notesLine(json: string | null | undefined): string {
    return this.parseNotes(json).filter(r => (r.c || 0) > 0).map(r => `${r.d}${r.t === 'C' ? ' coin' : ''} × ${r.c}`).join(' · ');
  }
  get noteRowsTotal(): number { return this.noteRows.reduce((s, r) => s + (r.c || 0) * r.d, 0); }
  startNotes(kind: 'take' | 'ret'): void {
    if (this.notesFor === kind) { this.notesFor = null; return; }
    this.notesFor = kind;
    this.noteRows = this.parseNotes(kind === 'take' ? this.pa.pa_take_denoms : this.pa.pa_return_denoms);
    this.potNotes = [];
    if (this.pa.pa_shop) this.imoneyBook.getMoneyNotes(this.pa.pa_shop).subscribe(
      r => this.potNotes = (r?.rows || []).map((x: any) => ({ mp_id: +x.mp_id, t: x.t, d: +x.d, c: +x.c })),
      () => this.potNotes = []);
  }
  /** Notes the pot holds now (Notes in hand), null when unknown. */
  haveOf(r: NoteCount): number | null {
    if (this.notesFor !== 'take' || !this.potNotes.length) return null;
    const id = this.takePotId;
    return this.potNotes.filter(n => n.mp_id === id && n.t === r.t && n.d === r.d).reduce((s, n) => s + n.c, 0);
  }
  applyNotes(): void {
    if (this.noteRows.some(r => (r.c || 0) < 0 || !Number.isInteger(r.c || 0))) {
      this.snackBarService.showError('Counts must be whole numbers, not negative'); return;
    }
    const out = this.noteRows.filter(r => (r.c || 0) > 0).map(r => ({ t: r.t, d: r.d, c: r.c }));
    const json = out.length ? JSON.stringify(out) : null;
    if (this.notesFor === 'take') {
      this.pa.pa_take_denoms = json;
      if (out.length) { this.mainCash = this.noteRowsTotal; this.applyCash(); }
    } else if (this.notesFor === 'ret') {
      this.pa.pa_return_denoms = json;
      if (out.length) this.pa.pa_cash_returned = this.noteRowsTotal;
    }
    this.notesFor = null;
  }
  clearNotes(kind: 'take' | 'ret'): void {
    if (kind === 'take') this.pa.pa_take_denoms = null; else this.pa.pa_return_denoms = null;
    if (this.notesFor === kind) this.notesFor = null;
  }

  ngAfterViewInit(): void {
    // Closing the form (Cancel, ×, Esc, click outside): stop autosave; changes stay on this device.
    $('#purchaseMoneyModal').on('hidden.bs.modal', () => {
      if (this.autosaveTimer) this.autosaveTick();   // capture the last keystrokes
      this.stopAutosave();
      if (this.savedSinceOpen) { this.savedSinceOpen = false; this.ipaService.refresh(); }
    });
  }

  ngOnDestroy(): void {
    if (this.autosaveTimer) this.autosaveTick();
    this.stopAutosave();
    $('#purchaseMoneyModal').off('hidden.bs.modal');
    this.subscription.unsubscribe();
  }

  /** Browser refresh / tab close while the form is open: write the device copy one last time. */
  @HostListener('window:beforeunload')
  onBeforeUnload(): void {
    if (this.autosaveTimer && this.compareSnap() !== this.serverSnap) this.writeDraft();
  }

  private loadAccounts(): void {
    this.ibankAccountService.getBankAccounts(0).subscribe(
      (data: BankAccount[]) => this.accounts = data,
      (error: any) => this.log('getBankAccounts', error)
    );
  }

  load(): void {
    this.ipaService.getPurchaseAdvances(this.filter).subscribe(
      (data: PurchaseAdvance[]) => {
        this.rows = data;
        const sum = (f: (r: PurchaseAdvance) => number | null) => data.reduce((s, r) => s + (f(r) || 0), 0);
        const open = data.filter(r => r.pa_status === 'Open');
        this.openCount = open.length;
        this.outstanding = open.reduce((s, r) => s + (r.pa_outstanding || 0), 0);
        this.takenCash = sum(r => r.pa_cash_taken);
        this.takenBank = sum(r => r.pa_bank_taken);
        this.purchased = sum(r => r.pa_bills_paid);
        this.tripTotalAll = sum(r => r.pa_expense_total);
        this.returned = sum(r => r.pa_total_returned);
        this.unpostedCount = data.filter(r => r.pa_status === 'Settled' && r.pa_posted_yn !== 'Y').length;
        this.pinnedBottomRowData = data.length === 0 ? [] : [{
          pa_cash_taken: this.takenCash, pa_bank_taken: this.takenBank, pa_total_taken: this.takenCash + this.takenBank,
          pa_bill_count: sum(r => r.pa_bill_count), pa_bills_amount: sum(r => r.pa_bills_amount),
          pa_bills_paid: this.purchased, pa_expense_total: this.tripTotalAll, pa_balance: sum(r => r.pa_balance),
          pa_cash_returned: sum(r => r.pa_cash_returned), pa_bank_returned: sum(r => r.pa_bank_returned)
        }];
      },
      (error: any) => this.log('getPurchaseAdvances', error)
    );
  }

  onRangeChange(range: DateRange): void {
    this.filter.from_date = range.from;
    this.filter.to_date = range.to;
    this.load();
  }

  onFilterShop(value: any): void { this.filter.shop = +value || 0; this.load(); }

  // ─── Form totals ─────────────────────────────────────────
  get shopAccounts(): BankAccount[] {
    return this.accounts.filter(b => b.ba_active_yn === 'Y' && (!b.ba_shop || b.ba_shop === this.pa.pa_shop)
      || b.ba_id === this.pa.pa_bank_account || b.ba_id === this.pa.pa_return_account);
  }

  get totalTaken(): number { return this.round((this.pa.pa_cash_taken || 0) + (this.pa.pa_bank_taken || 0)); }
  get billsAmount(): number { return this.round(this.bills.reduce((s, b) => s + (b.pab_bill_amount || 0), 0)); }
  get billsPaid(): number { return this.round(this.bills.reduce((s, b) => s + (b.pab_paid_amount || 0), 0)); }
  get tripTotal(): number { return this.round(this.trip.reduce((s, e) => s + (e.ex_amount || 0), 0)); }
  get spent(): number { return this.round(this.billsPaid + this.tripTotal); }
  /** Money left in hand after bills and trip expenses. */
  get balance(): number { return this.round(this.totalTaken - this.spent); }
  get returnedTotal(): number { return this.round((this.pa.pa_cash_returned || 0) + (this.pa.pa_bank_returned || 0)); }
  /** Balance still to be allocated to cash / bank (0 when the settlement adds up). */
  get unallocated(): number { return this.round(this.balance - this.returnedTotal); }
  get uploading(): boolean { return this.bills.some(b => b.uploading); }

  // ─── Open form ───────────────────────────────────────────
  createAdvance(): void {
    const p = new PurchaseAdvance();
    p.pa_date = format(new Date(), 'yyyy-MM-dd');
    p.pa_shop = this.filter.shop || (this.shops.length === 1 ? this.shops[0].s_id : 0);
    p.pa_person = this.currentUser.u_name || '';
    p.pa_pot = this.savingsPotOf(p.pa_shop);
    this.openForm(p, [], [], false);
    setTimeout(() => $('#pa_cash_taken').focus(), 400);
  }




  onEdit(row: PurchaseAdvance): void { this.fetchAndOpen(row.pa_id, row.pa_status === 'Settled'); }

  onSettle(row: PurchaseAdvance): void { this.fetchAndOpen(row.pa_id, true); }

  private fetchAndOpen(id: number, settle: boolean): void {
    forkJoin({
      pa: this.ipaService.getPurchaseAdvance(id),
      bills: this.ipaService.getPurchaseAdvanceBills(id),
      trip: this.ipaService.getPurchaseAdvanceExpenses(id)
    }).subscribe(
      ({ pa, bills, trip }) => {
        pa.pa_date = this.day(pa.pa_date);
        pa.pa_settle_date = this.day(pa.pa_settle_date);
        bills.forEach(b => b.pab_date = this.day(b.pab_date));
        trip.forEach(e => e.ex_date = this.day(e.ex_date));
        this.openForm(pa, bills, trip, settle);
      },
      (error: any) => this.log('getPurchaseAdvance', error)
    );
  }

  private openForm(p: PurchaseAdvance, bills: PurchaseAdvanceBill[], trip: Expense[], settle: boolean): void {
    this.pa = p;
    this.bills = bills;
    this.openedSuppliers = new Set(bills.map(b => this.supplierKey(b.pab_supplier_name)).filter(k => k));
    if (!this.qbizoSuppliers) this.loadQbizoSuppliers();   // try again: the network may be back
    this.trip = trip;
    this.settle = false;
    if (settle) this.setSettle(true);
    this.serverSettled = p.pa_status === 'Settled';
    this.loadExtras();
    this.serverSnap = this.compareSnap();       // what the server has now

    // Unsaved changes kept on this device from an earlier session?
    this.restoredAt = null;
    const draft = this.readDraft(this.draftKey());
    if (draft && this.compareSnap(draft.data) !== this.serverSnap) {
      this.applyDraft(draft.data);
      this.restoredAt = draft.savedAt;
    }
    this.lastSnap = this.compareSnap();
    this.autosaveState = this.restoredAt ? 'local' : 'idle';
    this.autosaveNote = '';
    this.serverDue = this.restoredAt ? Date.now() + 1500 : 0;

    $('#pa_shop').val(this.pa.pa_shop || 0).trigger('change');
    $('#purchaseMoneyModal').modal('show');
    this.startAutosave();
  }

  // ─── Autosave ────────────────────────────────────────────
  // 1. Every change is kept on this device (localStorage) within a second — survives closing the form,
  //    a browser refresh, a crash or a failed save; it is offered back the next time the entry is opened.
  // 2. ~2 s after typing stops, a complete open entry is also saved to the server (without settling).
  //    Settling, and changes to a settled / posted entry, still need the Save button.
  private draftKeyFor(id: number): string { return `mizara.pm-draft.${this.currentUser.u_id}.${id || 'new'}`; }
  private draftKey(): string { return this.draftKeyFor(this.pa.pa_id); }

  private draftData(): any {
    return {
      pa: this.pa,
      bills: this.bills.map(b => ({ ...b, uploading: undefined })),
      trip: this.trip,
      settle: this.settle
    };
  }

  /** Snapshot used to detect changes (ids left out so server-assigned ids do not count as edits). */
  private compareSnap(data: any = this.draftData()): string {
    const p = data.pa || {};
    return JSON.stringify({
      pa: [p.pa_date, p.pa_shop, p.pa_person, p.pa_purpose, p.pa_cash_taken, p.pa_bank_taken, p.pa_bank_account,
           p.pa_bank_reference, p.pa_settle_date, p.pa_cash_returned, p.pa_bank_returned, p.pa_return_account, p.pa_remarks,
           p.pa_pot, p.pa_return_pot, p.pa_extra_pots || '[]', p.pa_take_denoms || null, p.pa_return_denoms || null],
      bills: (data.bills || []).map((b: any) => [b.pab_date, b.pab_supplier_name, b.pab_bill_no, b.pab_bill_amount,
                                                 b.pab_paid_amount, b.pab_details, b.pab_file_path]),
      trip: (data.trip || []).map((e: any) => [e.ex_date, e.ex_category, e.ex_description, e.ex_paid_to, e.ex_amount]),
      settle: !!data.settle
    });
  }

  private readDraft(key: string): { savedAt: string; data: any } | null {
    try { return JSON.parse(localStorage.getItem(key) || 'null'); } catch { return null; }
  }

  private writeDraft(): void {
    try { localStorage.setItem(this.draftKey(), JSON.stringify({ savedAt: new Date().toISOString(), data: this.draftData() })); }
    catch { /* storage full / blocked — server autosave still runs */ }
  }

  private clearDraft(id: number = this.pa.pa_id): void { localStorage.removeItem(this.draftKeyFor(id)); }

  private applyDraft(d: any): void {
    const id = this.pa.pa_id;
    this.pa = Object.assign(new PurchaseAdvance(), this.pa, d.pa, { pa_id: id || d.pa?.pa_id || 0 });
    this.bills = (d.bills || []).map((b: any) => Object.assign(new PurchaseAdvanceBill(), b));
    this.trip = (d.trip || []).map((e: any) => Object.assign(new Expense(), e));
    this.settle = !!d.settle;
    this.loadExtras();
  }

  /** Throw away the restored device copy and reload what the server has. */
  discardDraft(): void {
    const id = this.pa.pa_id;
    this.clearDraft();
    this.restoredAt = null;
    if (id) {
      this.stopAutosave();
      this.fetchAndOpen(id, this.serverSettled);
    } else {
      this.stopAutosave();
      this.createAdvance();
    }
  }

  get hasNewDraft(): boolean { return !!this.readDraft(this.draftKeyFor(0)); }

  private startAutosave(): void {
    this.stopAutosave();
    this.autosaveTimer = setInterval(() => this.autosaveTick(), 1000);
  }

  private stopAutosave(): void {
    if (this.autosaveTimer) clearInterval(this.autosaveTimer);
    this.autosaveTimer = null;
  }

  private autosaveTick(): void {
    const snap = this.compareSnap();
    if (snap !== this.lastSnap) {
      this.lastSnap = snap;
      if (snap === this.serverSnap) {
        this.clearDraft();
        this.serverDue = 0;
        this.autosaveState = this.autosaveState === 'idle' ? 'idle' : 'server';
      } else {
        this.writeDraft();
        this.autosaveState = 'local';
        this.serverDue = Date.now() + 2000;
      }
    }
    if (this.serverDue && Date.now() >= this.serverDue && !this.autosaving && !this.manualSaving) {
      this.serverDue = 0;
      this.autosaveToServer();
    }
  }

  private autosaveToServer(): void {
    if (this.pa.pa_posted_yn === 'Y') { this.autosaveNote = 'Posted to the ledger — unmark it to change'; return; }
    if (this.serverSettled) { this.autosaveNote = 'Settled entry — click Save to apply changes'; return; }
    const problem = this.validationError(false);
    if (problem) { this.autosaveNote = problem; return; }

    const sentSnap = this.lastSnap;
    const wasNew = !this.pa.pa_id;
    this.autosaving = true;
    this.autosaveNote = '';
    this.autosaveState = 'saving';
    // Always saved as "money still out" — settling stays a deliberate Save.
    this.ipaService.createOrUpdatePurchaseAdvance(this.pa, this.bills, this.trip, false, this.currentUser.u_id, true).subscribe(
      (result: DbResult) => {
        this.autosaving = false;
        if (result.message !== 'Success') {
          this.autosaveState = 'local';
          this.autosaveNote = result.message;
          return;
        }
        if (wasNew) {
          this.clearDraft(0);
          this.pa.pa_id = result.id;
          this.pa.pa_status = 'Open';
        }
        this.savedSinceOpen = true;
        this.serverSnap = sentSnap;
        this.autosaveTime = new Date();
        if (this.lastSnap === sentSnap) {
          this.clearDraft();
          this.autosaveState = 'server';
        } else {
          this.writeDraft();             // more typing happened meanwhile — keep it and save again
          this.serverDue = Date.now() + 1000;
        }
        this.syncIds(result.id);
      },
      (error: any) => {
        this.autosaving = false;
        this.autosaveState = 'local';
        this.autosaveNote = 'Server not reachable — kept on this device';
        this.serverDue = Date.now() + 15000;   // retry later
        this.log('autosavePurchaseAdvance', error);
      }
    );
  }

  /** Give newly saved bill / expense rows their server ids so the next save updates instead of re-adding them. */
  private syncIds(id: number): void {
    forkJoin({
      bills: this.ipaService.getPurchaseAdvanceBills(id, true),
      trip: this.ipaService.getPurchaseAdvanceExpenses(id, true)
    }).subscribe(({ bills, trip }) => {
      if (this.pa.pa_id !== id) return;
      const billKey = (b: any) => [b.pab_supplier_name, b.pab_bill_no, +b.pab_bill_amount, +b.pab_paid_amount].join('|');
      const usedB = new Set(this.bills.filter(b => b.pab_id).map(b => b.pab_id));
      this.bills.filter(b => !b.pab_id).forEach(b => {
        const m = bills.find(s => !usedB.has(s.pab_id) && billKey(s) === billKey(b));
        if (m) { b.pab_id = m.pab_id; usedB.add(m.pab_id); }
      });
      const expKey = (e: any) => [e.ex_category, e.ex_description, +(e.ex_amount || 0)].join('|');
      const usedE = new Set(this.trip.filter(e => e.ex_id).map(e => e.ex_id));
      this.trip.filter(e => !e.ex_id).forEach(e => {
        const m = trip.find(s => !usedE.has(s.ex_id) && expKey(s) === expKey(e));
        if (m) { e.ex_id = m.ex_id; usedE.add(m.ex_id); }
      });
    });
  }

  get autosaveLabel(): string {
    switch (this.autosaveState) {
      case 'saving': return 'Saving…';
      case 'server': return `All changes saved${this.autosaveTime ? ' · ' + format(this.autosaveTime, 'HH:mm:ss') : ''}`;
      case 'local': return 'Saved on this device';
      default: return '';
    }
  }

  setSettle(on: boolean): void {
    this.settle = on;
    if (on && !this.pa.pa_settle_date) {
      const today = format(new Date(), 'yyyy-MM-dd');
      this.pa.pa_settle_date = this.pa.pa_date && this.pa.pa_date > today ? this.pa.pa_date : today;
    }
  }

  onShopChange(value: any): void {
    this.pa.pa_shop = +value || 0;
    const inShop = (id: number | null) => !!id && this.pots.some(p => p.mp_id === id && p.mp_shop === this.pa.pa_shop);
    if (!this.pa.pa_id) {
      if (!inShop(this.pa.pa_pot)) this.pa.pa_pot = this.savingsPotOf(this.pa.pa_shop);
      if (!inShop(this.pa.pa_return_pot)) this.pa.pa_return_pot = null;
      this.extras = this.extras.filter(x => !x.p || inShop(x.p));
      this.applyCash();
    }
    const ok = (id: number | null) => !id || this.shopAccounts.some(b => b.ba_id === id);
    if (!ok(this.pa.pa_bank_account)) this.pa.pa_bank_account = null;
    if (!ok(this.pa.pa_return_account)) this.pa.pa_return_account = null;
  }

  onBankTakenChange(): void {
    if ((this.pa.pa_bank_taken || 0) > 0 && !this.pa.pa_bank_account) this.pa.pa_bank_account = this.defaultAccount();
  }

  onBankReturnedChange(): void {
    if ((this.pa.pa_bank_returned || 0) > 0 && !this.pa.pa_return_account) {
      this.pa.pa_return_account = this.pa.pa_bank_account || this.defaultAccount();
    }
  }

  // ─── Bills ───────────────────────────────────────────────
  addBill(): void {
    const b = new PurchaseAdvanceBill();
    b.pab_date = this.lastDate();
    this.bills.push(b);
    const i = this.bills.length - 1;
    setTimeout(() => $('#pab_supplier_' + i).focus(), 50);
  }

  removeBill(i: number): void { this.bills.splice(i, 1); }

  /** Paid amount defaults to the bill amount (fully paid) until the user changes it. */
  onBillAmountChange(b: PurchaseAdvanceBill, value: number | null): void {
    if (b.pab_paid_amount == null || b.pab_paid_amount === b.pab_bill_amount) b.pab_paid_amount = value;
    b.pab_bill_amount = value;
  }

  onBillFile(event: Event, b: PurchaseAdvanceBill): void {
    const input = event.target as HTMLInputElement;
    const file = input.files && input.files[0];
    input.value = '';
    if (!file) return;
    if (file.size > 10 * 1024 * 1024) { this.snackBarService.showError('File is too large (max 10 MB)'); return; }
    b.uploading = true;
    this.ipaService.uploadBill(file).subscribe(
      (res: BillFileResult) => {
        b.uploading = false;
        b.pab_file_path = res.file_path;
        b.pab_file_name = res.file_name;
        this.snackBarService.showSuccess('Bill copy uploaded');
      },
      (error: any) => {
        b.uploading = false;
        this.snackBarService.showError(error?.error?.message || 'Upload failed');
        this.log('uploadBill', error);
      }
    );
  }

  clearBillFile(b: PurchaseAdvanceBill): void { b.pab_file_path = null; b.pab_file_name = null; }

  viewBill(b: PurchaseAdvanceBill): void {
    if (!b.pab_file_path) return;
    const win = window.open('', '_blank');   // open synchronously so pop-up blockers allow it
    this.ipaService.getBillFile(b.pab_file_path).subscribe(
      (blob: Blob) => {
        const url = URL.createObjectURL(blob);
        if (win) { win.location.href = url; } else { window.open(url, '_blank'); }
        setTimeout(() => URL.revokeObjectURL(url), 60000);
      },
      (error: any) => {
        win?.close();
        this.snackBarService.showError('Bill copy not found');
        this.log('getBillFile', error);
      }
    );
  }

  // ─── Trip expenses (travel, food, …) ─────────────────────
  addTrip(categoryName?: string): void {
    const e = new Expense();
    e.ex_date = this.lastDate();
    e.ex_payment_mode = 'Purchase';
    const cat = categoryName ? this.categories.find(c => c.md_name === categoryName) : undefined;
    e.ex_category = cat ? cat.md_id : null;
    e.ex_description = cat ? cat.md_name : '';
    this.trip.push(e);
    const i = this.trip.length - 1;
    setTimeout(() => $('#ex_amount_' + i).focus(), 50);
  }

  removeTrip(i: number): void { this.trip.splice(i, 1); }

  private lastDate(): string | null {
    const dates = [...this.bills.map(b => b.pab_date), ...this.trip.map(e => e.ex_date)].filter(d => !!d) as string[];
    return dates.length ? dates.sort()[dates.length - 1] : this.pa.pa_date;
  }

  // ─── Settlement helpers ──────────────────────────────────
  /** Puts the whole remaining balance back to cash or bank. */
  returnAllTo(target: 'Cash' | 'Bank'): void {
    const bal = Math.max(0, this.balance);
    if (target === 'Cash') {
      this.pa.pa_cash_returned = bal;
      this.pa.pa_bank_returned = 0;
    } else {
      this.pa.pa_bank_returned = bal;
      this.pa.pa_cash_returned = 0;
      this.onBankReturnedChange();
    }
  }

  /** Cash back to cash first (up to the cash taken), the rest to bank. */
  returnToSource(): void {
    const bal = Math.max(0, this.balance);
    const fromCash = Math.min(bal, this.pa.pa_cash_taken || 0);
    this.pa.pa_cash_returned = this.round(fromCash);
    this.pa.pa_bank_returned = this.round(bal - fromCash);
    this.onBankReturnedChange();
  }

  private defaultAccount(): number | null {
    const list = this.shopAccounts.filter(b => b.ba_active_yn === 'Y');
    return list.length ? (list.find(b => b.ba_type === 'Current') || list[0]).ba_id : null;
  }

  // ─── Save / delete ───────────────────────────────────────
  /** First problem that stops saving, or null. `withSettle` adds the settlement checks. */
  private validationError(withSettle: boolean): string | null {
    const p = this.pa;
    if (this.extras.some(x => (x.a || 0) > 0 && !x.p)) return 'Choose the pot the extra money came from';
    if (this.extras.some(x => (x.a || 0) < 0) || (this.mainCash || 0) < 0) return 'Amounts cannot be negative';
    if (this.uploading) return 'Waiting for the bill copy to finish uploading';
    if (!p.pa_date) return 'Please enter the date the money was taken';
    if (!p.pa_shop) return 'Please select a shop';
    if (this.totalTaken <= 0) return 'Enter the money taken from cash and / or bank';
    if ((p.pa_bank_taken || 0) > 0 && !p.pa_bank_account) return 'Select the bank account the money was taken from';
    for (const [i, b] of this.bills.entries()) {
      if (!b.pab_supplier_name?.trim()) return `Bill ${i + 1}: enter the supplier name`;
      if (this.supplierNotInQbizo(b)) return `Bill ${i + 1}: pick the supplier from the Qbizo list ("${b.pab_supplier_name.trim()}" is not a Qbizo supplier)`;
      if (!b.pab_bill_amount || b.pab_bill_amount <= 0) return `Bill ${i + 1}: bill amount must be greater than zero`;
      if ((b.pab_paid_amount || 0) < 0) return `Bill ${i + 1}: paid amount cannot be negative`;
    }
    for (const [i, e] of this.trip.entries()) {
      if (!e.ex_category) return `Expense ${i + 1}: select the category`;
      if (!e.ex_amount || e.ex_amount <= 0) return `Expense ${i + 1}: amount must be greater than zero`;
    }
    if (this.hasNotes(p.pa_take_denoms)) {
      if (!this.isCashPotId(this.takePotId)) return 'Notes taken: clear the note count (the money is not from a cash pot)';
      if (this.notesTotalOf(p.pa_take_denoms) !== (this.mainCash || 0))
        return `Notes taken add up to ₹ ${this.money(this.notesTotalOf(p.pa_take_denoms))} but the cash taken from ${this.potName(p.pa_pot)} is ₹ ${this.money(this.mainCash || 0)} — count again or clear the notes`;
    }
    if (this.balance < 0) return `Bills paid + expenses are ₹ ${this.money(-this.balance)} more than the money taken. Increase the money taken.`;
    if (withSettle) {
      if (!p.pa_settle_date) return 'Please enter the settlement date';
      if (p.pa_settle_date < (p.pa_date || '')) return 'Settlement date cannot be before the date taken';
      if (this.unallocated !== 0) return `Allocate the balance of ₹ ${this.money(this.balance)} to cash / bank (₹ ${this.money(this.unallocated)} left)`;
      if ((p.pa_bank_returned || 0) > 0 && !p.pa_return_account) return 'Select the account the balance was returned to';
      if (this.hasNotes(p.pa_return_denoms)) {
        if (!this.isCashPotId(this.retPotId)) return 'Notes put back: clear the note count (the balance is not going to a cash pot)';
        if (this.notesTotalOf(p.pa_return_denoms) !== (p.pa_cash_returned || 0))
          return `Notes put back add up to ₹ ${this.money(this.notesTotalOf(p.pa_return_denoms))} but the cash returned is ₹ ${this.money(p.pa_cash_returned || 0)} — count again or clear the notes`;
      }
    }
    return null;
  }

  save(): void {
    if (this.autosaving) { setTimeout(() => this.save(), 400); return; }   // let a background save finish first
    const problem = this.validationError(this.settle);
    if (problem) { this.snackBarService.showError(problem); return; }

    const p = this.pa;
    const isUpdate = !!p.pa_id;
    const settling = this.settle;
    this.manualSaving = true;
    this.ipaService.createOrUpdatePurchaseAdvance(p, this.bills, this.trip, settling, this.currentUser.u_id).subscribe(
      (result: DbResult) => {
        this.manualSaving = false;
        if (result.message === 'Success') {
          this.clearDraft();
          this.clearDraft(0);
          this.stopAutosave();
          this.snackBarService.showSuccess(settling ? 'Purchase money settled' : isUpdate ? 'Purchase money updated' : 'Purchase money recorded');
          this.ipaService.refresh();
          this.loadAccounts();
          $('#purchaseMoneyModal').modal('hide');
          // Purchase complete → show the ledger entry to post
          if (settling) setTimeout(() => this.openLedger(result.id), 450);
        } else {
          this.snackBarService.showError(result.message + ' — your entries are kept on this device.');
        }
      },
      (error: any) => {
        this.manualSaving = false;
        this.snackBarService.showError('Could not reach the server — your entries are kept on this device.');
        this.log('createOrUpdatePurchaseAdvance', error);
      }
    );
  }

  onDelete(row: PurchaseAdvance): void {
    Swal.fire({
      title: 'Delete purchase money?',
      html: `${row.pa_purpose || 'Purchase'} — ${this.fmtDate(row.pa_date)}<br><b>₹ ${this.money(row.pa_total_taken)}</b> taken`
        + (row.pa_bill_count || row.pa_expense_total ? '<br><small>Its bills and travel / food expenses are removed too.</small>' : '')
        + (row.pa_status === 'Settled' ? '<br><small>The returned balance is removed from Daily Cash / the ledger.</small>' : ''),
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.ipaService.deletePurchaseAdvance(row.pa_id).subscribe(
        (result: DbResult) => {
          if (result.message === 'Success') {
            this.snackBarService.showSuccess('Successfully Removed');
            this.ipaService.refresh();
            this.loadAccounts();
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('deletePurchaseAdvance', error)
      );
    });
  }

  // ─── Ledger entry recommendation ─────────────────────────
  openLedger(id: number): void {
    forkJoin({
      pa: this.ipaService.getPurchaseAdvance(id),
      lines: this.ipaService.getPurchaseAdvanceJournal(id)
    }).subscribe(
      ({ pa, lines }) => {
        this.jPa = pa;
        this.journal = lines;
        this.journalView = 'Consolidated';
        this.postVoucherNo = pa.pa_voucher_no || '';
        this.postDate = this.day(pa.pa_posted_date) || this.day(pa.pa_settle_date) || format(new Date(), 'yyyy-MM-dd');
        $('#ledgerEntryModal').modal('show');
      },
      (error: any) => this.log('getPurchaseAdvanceJournal', error)
    );
  }

  /** Vouchers of the current view, each with its lines and totals. */
  get vouchers(): { no: number; date: string; type: string; lines: PurchaseJournalLine[]; dr: number; cr: number }[] {
    const map = new Map<number, PurchaseJournalLine[]>();
    this.journal.filter(l => l.je_view === this.journalView)
      .forEach(l => map.set(l.je_voucher, [...(map.get(l.je_voucher) || []), l]));
    return [...map.entries()].map(([no, lines]) => ({
      no, lines,
      date: lines[0].je_date,
      type: lines[0].je_voucher_type,
      dr: this.round(lines.reduce((s, l) => s + (l.je_debit || 0), 0)),
      cr: this.round(lines.reduce((s, l) => s + (l.je_credit || 0), 0))
    }));
  }

  /** Plain-text voucher(s) for pasting into the accounts package / WhatsApp / email. */
  private journalText(): string {
    const out: string[] = [`${this.jPa.pa_purpose || 'Purchase'} — Purchase Money #${this.jPa.pa_id} (${this.journalView})`];
    for (const v of this.vouchers) {
      out.push('', `${v.type} voucher ${v.no} — ${this.fmtDate(v.date)}`, 'Dr/Cr\tLedger\tGroup\tDebit\tCredit\tNarration');
      v.lines.forEach(l => out.push([
        l.je_debit ? 'Dr' : 'Cr', l.je_account, l.je_group,
        l.je_debit ? this.money(l.je_debit) : '', l.je_credit ? this.money(l.je_credit) : '', l.je_narration || ''
      ].join('\t')));
      out.push(['', 'Total', '', this.money(v.dr), this.money(v.cr), ''].join('\t'));
    }
    return out.join('\n');
  }

  copyJournal(): void {
    navigator.clipboard.writeText(this.journalText()).then(
      () => this.snackBarService.showSuccess('Ledger entry copied'),
      () => this.snackBarService.showError('Could not copy — use Export instead')
    );
  }

  exportJournal(): void {
    const q = (s: any) => `"${String(s ?? '').replace(/"/g, '""')}"`;
    const rows = [['Voucher', 'Type', 'Date', 'Dr/Cr', 'Ledger', 'Group', 'Debit', 'Credit', 'Narration'].map(q).join(',')];
    this.vouchers.forEach(v => v.lines.forEach(l => rows.push([
      v.no, v.type, this.day(v.date), l.je_debit ? 'Dr' : 'Cr', l.je_account, l.je_group,
      l.je_debit ?? '', l.je_credit ?? '', l.je_narration
    ].map(q).join(','))));
    const blob = new Blob(['﻿' + rows.join('\r\n')], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `ledger-entry-purchase-${this.jPa.pa_id}-${this.journalView.toLowerCase()}.csv`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }

  printJournal(): void {
    const el = document.getElementById('ledgerPrintArea');
    const win = window.open('', '_blank', 'width=900,height=700');
    if (!el || !win) return;
    win.document.write(`<html><head><title>Ledger Entry - Purchase Money #${this.jPa.pa_id}</title><style>
      body{font-family:Arial,sans-serif;font-size:12px;color:#222;margin:20px}
      table{width:100%;border-collapse:collapse;margin-bottom:14px}th,td{border:1px solid #bbb;padding:5px 7px;text-align:left}
      th{background:#eef3f6}.text-right{text-align:right}.je-voucher-head{font-weight:bold;margin:12px 0 4px}
      .je-cr td:nth-child(2){padding-left:24px}tfoot td{font-weight:bold}.no-print{display:none}
    </style></head><body>${el.innerHTML}</body></html>`);
    win.document.close();
    win.focus();
    win.print();
  }

  markPosted(posted: boolean): void {
    if (posted && !this.postVoucherNo.trim()) { this.snackBarService.showError('Enter the voucher number from your books'); return; }
    this.ipaService.markPurchaseAdvancePosted(this.jPa.pa_id, posted, this.postVoucherNo.trim(), this.postDate, this.currentUser.u_id).subscribe(
      (result: DbResult) => {
        if (result.message === 'Success') {
          this.snackBarService.showSuccess(posted ? 'Marked as posted to the ledger' : 'Posting mark removed');
          this.jPa.pa_posted_yn = posted ? 'Y' : 'N';
          this.jPa.pa_voucher_no = posted ? this.postVoucherNo.trim() : '';
          this.ipaService.refresh();
          if (posted) $('#ledgerEntryModal').modal('hide');
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => this.log('markPurchaseAdvancePosted', error)
    );
  }

  showUnposted(): void {
    this.filter.status = 'Unposted';
    this.load();
  }

  // ─── Helpers ─────────────────────────────────────────────
  onGridModelUpdated(): void { this.paGrid?.api?.autoSizeAllColumns(); }

  onExport(): void { this.paGrid?.api?.exportDataAsCsv({ fileName: 'purchase-money.csv' }); }

  trackByIndex(i: number): number { return i; }
  trackByVoucher(_: number, v: { no: number }): number { return v.no; }

  private amountStyle(color: string) {
    return (p: any): any => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : color });
  }

  money(value: any, blankZero = false): string {
    if (value == null || (blankZero && Number(value) === 0)) return '';
    return Number(value).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  private day(v: any): string | null { return v ? String(v).substring(0, 10) : null; }

  private round(v: number): number { return Math.round(v * 100) / 100; }

  private fmtDate(value: any): string {
    return value ? format(new Date(value), 'dd MMM yyyy') : '';
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
