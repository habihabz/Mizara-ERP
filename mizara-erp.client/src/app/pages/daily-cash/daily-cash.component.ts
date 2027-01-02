import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { forkJoin, Subscription } from 'rxjs';
import { ColDef, DomLayoutType, RowClassParams } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { addDays, endOfMonth, format, startOfMonth, subDays } from 'date-fns';
import Swal from 'sweetalert2';
import { DailyCash, DailyCashBank, DailyCashFilter, Denomination, DENOMINATIONS } from '../../models/daily-cash.model';
import { Shop } from '../../models/shop.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { DateRange } from '../../directives/date-range.directive';
import { IuserService } from '../../services/iuser.service';
import { IDailyCashService } from '../../services/idaily-cash.service';
import { IShopService } from '../../services/ishop.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { Expense, ExpenseFilter } from '../../models/expense.model';
import { Employee } from '../../models/employee.model';
import { BankAccount } from '../../models/bank-account.model';
import { MasterData } from '../../models/master.data.model';
import { RequestParms } from '../../models/requestParms';
import { MoneyMovement, MoneyPot } from '../../models/money-book.model';
import { SalaryAdvance, StaffPurchase, StaffSalaryFilter } from '../../models/staff-salary.model';
import { IExpenseService } from '../../services/iexpense.service';
import { IStaffSalaryService } from '../../services/istaff-salary.service';
import { IEmployeeService } from '../../services/iemployee.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { IMasterDataService } from '../../services/imaster.data.service';
import { advancePayProblem } from '../../directives/advance-pay.component';
import { IMoneyBookService } from '../../services/imoney-book.service';
import { QbizoService } from '../../services/qbizo.service';
import { chooseDay, handTotal, HandTotal, isNight } from './day-choice';
declare var $: any;

@Component({
  selector: 'app-daily-cash',
  templateUrl: './daily-cash.component.html',
  styleUrls: ['./daily-cash.component.css']
})
export class DailyCashComponent implements OnInit, OnDestroy {
  pageLink: string = 'daily-cash';
  domLayout: DomLayoutType = 'autoHeight';

  rows: DailyCash[] = [];
  filter: DailyCashFilter = new DailyCashFilter();
  shops: Shop[] = [];
  currentUser: User = new User();
  subscription: Subscription = new Subscription();

  totals = { erpCash: 0, erpBank: 0, cashDiff: 0, bankDiff: 0, savings: 0 };
  closedDays: number = 0;
  savingsTarget: number = 0;
  pinnedBottomRowData: any[] = [];

  // Day being edited in the modal
  dc: DailyCash = new DailyCash();
  banks: DailyCashBank[] = [];
  denoms: Denomination[] = [];
  private loadingDay = false;

  @ViewChild('cashGrid') cashGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private idailyCashService: IDailyCashService,
    private ishopService: IShopService,
    private iexpenseService: IExpenseService,
    private istaffService: IStaffSalaryService,
    private iemployeeService: IEmployeeService,
    private ibankService: IBankAccountService,
    private imasterDataService: IMasterDataService,
    private imoneyBook: IMoneyBookService,
    private qbizo: QbizoService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Date", field: "dc_date", pinned: 'left', tooltipValueGetter: () => 'Show this day',
      cellStyle: (p) => p.node?.rowPinned ? null : { color: '#2b7cb3', cursor: 'pointer', textDecoration: 'underline' },
      onCellClicked: (p) => { if (!p.node?.rowPinned) this.openHistoryDay(p.data); },
      valueFormatter: (p) => p.node?.rowPinned ? 'Total' : this.fmtDate(p.value) },
    { headerName: "Shop", field: "dc_shop_name" },
    {
      headerName: "Status", field: "dc_status",
      cellStyle: (p) => p.node.rowPinned ? null : { color: p.value === 'Closed' ? '#28a745' : '#d58512', fontWeight: 'bold' }
    },
    { headerName: "Opening Cash", field: "dc_opening_cash", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "ERP Cash", field: "dc_erp_cash", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Cash Expenses", field: "dc_expenses", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Purchase Cash (net)", field: "dc_purchase_cash", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Salary & Other (net)", field: "dc_other_cash", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Deposited", field: "dc_bank_deposit", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Savings", field: "dc_savings", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Savings To", valueGetter: (p) => p.node?.rowPinned ? '' : (p.data.dc_savings > 0 ? (p.data.dc_savings_account_name || 'Savings box') : '') },
    { headerName: "Expected Cash", field: "dc_expected_cash", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Closing Cash", field: "dc_closing_cash", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right', fontWeight: 'bold' } },
    { headerName: "Cash Diff", field: "dc_cash_difference", valueFormatter: (p) => this.money(p.value), cellStyle: (p) => this.diffCellStyle(p) },
    { headerName: "Bank Opening", field: "dc_bank_opening", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "ERP Bank", field: "dc_erp_bank", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Received In", field: "dc_collection_account_name" },
    { headerName: "Bank Expenses", field: "dc_bank_expenses", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Purchase Bank (net)", field: "dc_purchase_bank", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Bank Salary & Other (net)", field: "dc_other_bank", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Expected Bank", field: "dc_expected_bank", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Bank Closing", field: "dc_bank_closing", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right', fontWeight: 'bold' } },
    { headerName: "Bank Diff", field: "dc_bank_difference", valueFormatter: (p) => this.money(p.value), cellStyle: (p) => this.diffCellStyle(p) },
    { headerName: "Remarks", field: "dc_remarks" },
    { headerName: "Closed By", field: "dc_closed_by_name" },
    {
      headerName: 'Opening', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Opening', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-sun-o',
        onEdit: (data: any) => this.onEdit(data)
      }
    },
    {
      headerName: 'Close', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Close', action: 'onClose', cssClass: 'btn btn-success', icon: 'fa fa-moon-o',
        onClose: (data: any) => this.onCloseRow(data)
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

  getRowStyle = (p: RowClassParams): any =>
    p.node.rowPinned ? { background: '#669999', color: '#fff', fontWeight: 'bold' } : undefined;

  ngOnInit(): void {
    const now = new Date();
    this.filter.from_date = format(startOfMonth(now), 'yyyy-MM-dd');
    this.filter.to_date = format(endOfMonth(now), 'yyyy-MM-dd');
    this.loadList();
    this.subscription.add(this.idailyCashService.refresh$.subscribe(() => this.loadList()));

    this.ishopService.getShops().subscribe(
      (data: Shop[]) => { this.shops = data; this.pickDay(); },
      (error: any) => this.log('getShops', error)
    );
    this.subscription.add(this.idailyCashService.refresh$.subscribe(() => { this.loadToday(); this.loadPending(); }));
    this.dayClock = setInterval(() => this.onDayClock(), 60000);
    this.loadLookups();
    // The new-day template carries the configured daily savings target.
    this.idailyCashService.getDailyCash(0, 0, null).subscribe(
      (d: DailyCash) => this.savingsTarget = d.dc_savings_target || 0,
      (error: any) => this.log('getDailyCash', error)
    );
  }

  ngOnDestroy(): void { this.subscription.unsubscribe(); clearInterval(this.dayClock); }

  // ─── List ────────────────────────────────────────────────
  loadList(): void {
    this.idailyCashService.getDailyCashList(this.filter).subscribe(
      (data: DailyCash[]) => {
        this.rows = data;
        const sum = (f: (r: DailyCash) => number | null) => data.reduce((s, r) => s + (f(r) || 0), 0);
        this.totals = {
          erpCash: sum(r => r.dc_erp_cash),
          erpBank: sum(r => r.dc_erp_bank),
          cashDiff: sum(r => r.dc_cash_difference),
          bankDiff: sum(r => r.dc_bank_difference),
          savings: sum(r => r.dc_savings),
        };
        this.closedDays = data.filter(r => r.dc_status === 'Closed').length;
        this.pinnedBottomRowData = data.length === 0 ? [] : [{
          dc_opening_cash: null,
          dc_erp_cash: this.totals.erpCash,
          dc_expenses: sum(r => r.dc_expenses),
          dc_purchase_cash: sum(r => r.dc_purchase_cash),
          dc_purchase_bank: sum(r => r.dc_purchase_bank),
          dc_other_cash: sum(r => r.dc_other_cash),
          dc_other_bank: sum(r => r.dc_other_bank),
          dc_bank_deposit: sum(r => r.dc_bank_deposit),
          dc_savings: this.totals.savings,
          dc_cash_difference: this.totals.cashDiff,
          dc_erp_bank: this.totals.erpBank,
          dc_bank_expenses: sum(r => r.dc_bank_expenses),
          dc_bank_difference: this.totals.bankDiff,
        }];
      },
      (error: any) => this.log('getDailyCashList', error)
    );
  }

  onRangeChange(range: DateRange): void {
    this.filter.from_date = range.from;
    this.filter.to_date = range.to;
    this.loadList();
  }

  onFilterShopChange(value: any): void {
    const shop = +value || 0;
    if (shop === this.filter.shop) return;   // set by openHistoryDay()
    this.filter.shop = shop;
    this.loadList();
    this.dayChosen ? (this.setDay(this.day), this.loadPending()) : this.pickDay();
  }

  // ─── Day tab: one day (today unless another is chosen) with its money in and out ──
  view: 'today' | 'history' = 'today';
  today: DailyCash | null = null;
  todayExpenses: Expense[] = [];
  todayAdvances: SalaryAdvance[] = [];
  todayPurchases: StaffPurchase[] = [];
  staffNote = '';
  employees: Employee[] = [];
  bankAccounts: BankAccount[] = [];
  categories: MasterData[] = [];
  pots: MoneyPot[] = [];
  /** The day shown, yyyy-MM-dd. Open / Close Day and new entries on the page go to this day. */
  day = format(new Date(), 'yyyy-MM-dd');
  /** The last earlier day that is still open ('' = none). */
  pendingDay = '';
  otherMoves: MoneyMovement[] = [];
  /** Cash + bank at the end of the day shown (money book). */
  hand: HandTotal | null = null;
  private staffAllowed = false;
  get shownMoves(): MoneyMovement[] { return this.staffAllowed ? this.otherMoves : []; }   // the list names salaries
  private dayChosen = false;   // picked by the user, so the clock does not move it before the morning
  private dayClock: any;
  private clockKey = this.clockState();
  get realToday(): string { return format(new Date(), 'yyyy-MM-dd'); }
  get isToday(): boolean { return this.day === this.realToday; }
  get dayTitle(): string {
    if (this.isToday) return 'Today';
    return this.day === format(subDays(new Date(), 1), 'yyyy-MM-dd') ? 'Yesterday' : format(this.dayAsDate, 'dd MMM yyyy');
  }
  /** "today" / "on 01 Jan", for the captions of the cards. */
  get dayWord(): string { return this.isToday ? 'today' : 'on ' + format(this.dayAsDate, 'dd MMM'); }
  private get dayAsDate(): Date { return new Date(this.day + 'T00:00:00'); }

  private clockState(): string { const n = new Date(); return format(n, 'yyyy-MM-dd') + isNight(n); }
  /** A page left open moves on by itself: after midnight only if the day is closed, in the morning always. */
  private onDayClock(): void {
    const key = this.clockState();
    if (key === this.clockKey) return;
    this.clockKey = key;
    if (!isNight(new Date())) this.dayChosen = false;
    this.dayChosen ? this.loadPending() : this.pickDay();
  }

  /** Start on today, or after midnight on yesterday while it still has to be closed. */
  private pickDay(): void { this.loadDayChoice(true); }
  private loadPending(): void { this.loadDayChoice(false); }
  private loadDayChoice(pick: boolean): void {
    const shop = this.todayShop, now = new Date();
    if (!shop) return;
    const f = Object.assign(new DailyCashFilter(), { shop, from_date: format(subDays(now, 31), 'yyyy-MM-dd'), to_date: format(now, 'yyyy-MM-dd') });
    this.idailyCashService.getDailyCashList(f).subscribe((rows: DailyCash[]) => {
      if (shop !== this.todayShop) return;
      const c = chooseDay(now, rows);
      this.pendingDay = c.pending;
      if (pick) this.setDay(c.day);
    }, (e: any) => { this.log('getDailyCashList', e); if (pick) this.setDay(this.realToday); });
  }

  private setDay(day: string): void {
    this.day = day;
    this.today = null;
    this.todayBanks = []; this.todayExpenses = []; this.todayAdvances = []; this.todayPurchases = []; this.otherMoves = []; this.hand = null;
    this.loadToday();
  }
  /** Chosen by the user (arrows, calendar, History). Days to come cannot be opened. */
  goToDay(day: string): void {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day || '') || day < '2000') return;   // still typing the date
    this.dayChosen = day < this.realToday;
    this.setDay(day > this.realToday ? this.realToday : day);
  }
  moveDay(by: number): void { this.goToDay(format(addDays(this.dayAsDate, by), 'yyyy-MM-dd')); }

  openHistoryDay(row: DailyCash): void {
    if (!row?.dc_date || !row.dc_shop) return;
    if (row.dc_shop !== this.todayShop) {
      this.filter.shop = row.dc_shop;
      $('#filterShop').val(row.dc_shop).trigger('change');
      this.loadList();
      this.loadPending();
    }
    this.view = 'today';
    this.goToDay(this.toInputDate(row.dc_date) || '');
  }
  get todayShop(): number { return this.filter.shop || (this.shops.length ? this.shops[0].s_id : 0); }
  get todayShopName(): string { return this.shops.find(s => s.s_id === this.todayShop)?.s_name || ''; }
  get todayRow(): DailyCash | undefined { return this.today && this.today.dc_id > 0 ? this.today : undefined; }
  get todayExpenseTotal(): number { return this.todayExpenses.reduce((s, e) => s + (e.ex_amount || 0), 0); }
  get todayAdvanceTotal(): number { return this.todayAdvances.reduce((s, a) => s + (a.sa_amount || 0), 0); }
  get todayPurchaseTotal(): number { return this.todayPurchases.reduce((s, p) => s + (p.stp_amount || 0), 0); }
  get shopEmployees(): Employee[] {
    return this.employees.filter(e => e.e_active_yn !== 'N')
      .sort((a, b) => (+(b.e_shop === this.todayShop) - +(a.e_shop === this.todayShop)) || a.e_name.localeCompare(b.e_name));
  }
  get shopBanks(): BankAccount[] {
    return this.bankAccounts.filter(b => b.ba_active_yn !== 'N' && (!b.ba_shop || b.ba_shop === this.todayShop));
  }
  get shopPots(): MoneyPot[] { return this.pots.filter(p => p.mp_shop === this.todayShop && p.mp_type !== 'Bank' && p.mp_active_yn !== 'N'); }
  potLabel(id: number | null): string { return id ? (this.pots.find(p => p.mp_id === id)?.mp_name || 'Pot') : 'Cash box'; }

  private loadLookups(): void {
    this.iemployeeService.getEmployees().subscribe((d: Employee[]) => this.employees = d, (e: any) => this.log('getEmployees', e));
    this.ibankService.getBankAccounts(0).subscribe((d: BankAccount[]) => this.bankAccounts = d, (e: any) => this.log('getBankAccounts', e));
    const parms = new RequestParms();
    parms.type = 'Expense Category';
    this.imasterDataService.getMasterDatasByType(parms).subscribe(
      (d: MasterData[]) => this.categories = d.filter(c => c.md_active_yn !== 'N'), (e: any) => this.log('getMasterDatasByType', e));
    this.imoneyBook.getMoneyPots(0).subscribe((d: MoneyPot[]) => this.pots = d, (e: any) => this.log('getMoneyPots', e));
  }

  loadToday(): void {
    const shop = this.todayShop, date = this.day;
    if (!shop) return;
    // A slow answer for a day the user has already left must not be shown.
    const here = () => this.day === date && this.todayShop === shop;
    this.idailyCashService.getDailyCash(0, shop, date).subscribe((d: DailyCash) => { if (here()) this.today = d; }, (e: any) => this.log('getDailyCash', e));
    this.ibankService.getBankAccounts(0).subscribe((d: BankAccount[]) => this.bankAccounts = d, (e: any) => this.log('getBankAccounts', e));
    this.idailyCashService.getDailyCashBanks(0, shop, date).subscribe((d: DailyCashBank[]) => { if (here()) this.todayBanks = d; }, (e: any) => this.log('getDailyCashBanks', e));
    this.idailyCashService.getCollectionAccount(shop).subscribe((r: DbResult) => this.collectionAccount = r.id || null, (e: any) => this.log('getCollectionAccount', e));
    this.iexpenseService.getExpenses(Object.assign(new ExpenseFilter(), { shop, from_date: date, to_date: date }))
      .subscribe((d: Expense[]) => { if (here()) this.todayExpenses = d.filter(e => e.ex_payment_mode !== 'Purchase'); }, (e: any) => this.log('getExpenses', e));
    const f = new StaffSalaryFilter();
    f.shop = shop;
    f.month = date.substring(0, 7);
    this.staffNote = '';
    this.loadMoneyOfDay(shop, date, here);
    const onStaffError = (e: any) => {
      if (e?.status === 403) this.staffNote = 'Salary advances and staff purchases are only for supervisors.';
      else this.log('getSalaryAdvances', e);
    };
    this.istaffService.getSalaryAdvances(f).subscribe((d: SalaryAdvance[]) => {
      if (!here()) return;
      this.todayAdvances = d.filter(a => this.toInputDate(a.sa_date) === date);
      this.staffAllowed = true;
    }, onStaffError);
    this.istaffService.getStaffPurchases(f).subscribe((d: StaffPurchase[]) => { if (here()) this.todayPurchases = d.filter(p => this.toInputDate(p.stp_date) === date); }, onStaffError);
  }

  /** Total in hand, and every other movement of the day: sales, salary, purchase money, transfers, deposits… */
  private loadMoneyOfDay(shop: number, date: string, here: () => boolean): void {
    this.imoneyBook.getMoneyBook(shop, 0, date, date).subscribe((b: { pots: MoneyPot[]; rows: MoneyMovement[] }) => {
      if (!here()) return;
      this.hand = handTotal(date, b.pots, b.rows);
      this.otherMoves = (b.rows || []).filter(m => m.mv_source_type !== 'Expense' && m.mv_type !== 'Salary advance');
    }, (e: any) => this.log('getMoneyBook', e));
  }

  /** Today's opening / closing per bank account (from the day's register). */
  todayBanks: DailyCashBank[] = [];
  todayBankOf(id: number): DailyCashBank | undefined { return this.todayBanks.find(b => b.dcb_account === id); }
  /** Only the chosen daily collection account is shown on the Today page. */
  get collectionBank(): BankAccount | undefined { return this.shopBanks.find(b => b.ba_id === this.collectionAccount); }

  // Daily collection account of the shop (card / UPI received here; Daily Cash default)
  collectionAccount: number | null = null;
  saveCollectionAccount(): void {
    this.idailyCashService.setCollectionAccount(this.todayShop, this.collectionAccount || 0).subscribe((r: DbResult) => {
      if (r.id > 0) { this.snackBarService.showSuccess('Daily collection account saved'); this.loadToday(); }
      else this.snackBarService.showError(r.message);
    }, (e: any) => this.log('setCollectionAccount', e));
  }

  // ─── Bank closing balances filled in automatically at close ───
  /** Accounts whose closing balance follows opening + today's collections / deposit / savings until typed over. */
  autoBanks = new Set<number>();
  expectedFor(b: DailyCashBank): number {
    const d = this.dc, id = b.dcb_account;
    let v = b.dcb_opening_balance || 0;
    if (id === d.dc_collection_account) v += (d.dc_erp_bank || 0) - this.savingsFromBank;
    if (id === d.dc_deposit_account) v += d.dc_bank_deposit || 0;
    if (id === d.dc_savings_account) v += d.dc_savings || 0;
    return this.round(v);
  }
  closingOf(b: DailyCashBank): number | null { return this.autoBanks.has(b.dcb_account) ? this.expectedFor(b) : b.dcb_closing_balance; }
  setClosing(b: DailyCashBank, v: any): void {
    this.autoBanks.delete(b.dcb_account);
    b.dcb_closing_balance = v === '' || v == null ? null : +v;
  }

  // Expense
  expense: Expense = new Expense();
  addExpense(e?: Expense): void {
    if (e && e.ex_id) {
      this.expense = Object.assign(new Expense(), e, { ex_date: this.toInputDate(e.ex_date) });
    } else {
      this.expense = Object.assign(new Expense(), { ex_date: this.day, ex_shop: this.todayShop, ex_payment_mode: 'Cash' });
    }
    $('#dcExpenseModal').modal('show');
  }
  saveExpense(): void {
    const e = this.expense;
    if (!e.ex_category) { this.snackBarService.showError('Select the category'); return; }
    if (!e.ex_description?.trim()) { this.snackBarService.showError('Enter what it was for'); return; }
    if (!((e.ex_amount || 0) > 0)) { this.snackBarService.showError('Amount must be more than zero'); return; }
    if (e.ex_payment_mode === 'Bank' && !e.ex_account) { this.snackBarService.showError('Select the bank account'); return; }
    this.iexpenseService.createOrUpdateExpense(e, this.currentUser.u_id).subscribe((r: DbResult) => {
      if (r.message === 'Success') {
        this.snackBarService.showSuccess('Expense saved');
        $('#dcExpenseModal').modal('hide');
        this.idailyCashService.refresh();
      } else this.snackBarService.showError(r.message);
    }, (err: any) => this.log('createOrUpdateExpense', err));
  }

  // Salary advance
  advance: SalaryAdvance = new SalaryAdvance();
  addAdvance(a?: SalaryAdvance): void {
    this.advance = a && a.sa_id
      ? Object.assign(new SalaryAdvance(), a, { sa_date: this.toInputDate(a.sa_date), sa_month: (a.sa_month || '').substring(0, 7) })
      : Object.assign(new SalaryAdvance(), { sa_date: this.day, sa_month: this.day.substring(0, 7), sa_payment_mode: 'Cash' });
    $('#dcAdvanceModal').modal('show');
    setTimeout(() => $('#dca_emp').val(this.advance.sa_employee || '').trigger('change'));
  }
  saveAdvance(): void {
    const a = this.advance;
    if (!a.sa_employee) { this.snackBarService.showError('Select the staff member'); return; }
    const problem = advancePayProblem(a);
    if (problem) { this.snackBarService.showError(problem); return; }
    a.sa_cre_by = this.currentUser.u_id;
    const body = Object.assign(new SalaryAdvance(), a, { sa_month: a.sa_month ? a.sa_month + '-01' : null });
    this.istaffService.createOrUpdateSalaryAdvance(body).subscribe((r: DbResult) => {
      if (r.id > 0) {
        this.snackBarService.showSuccess('Salary advance saved');
        $('#dcAdvanceModal').modal('hide');
        this.idailyCashService.refresh();
      } else this.snackBarService.showError(r.message);
    }, (err: any) => this.staffError(err, 'createOrUpdateSalaryAdvance'));
  }

  // Staff purchase
  purchase: StaffPurchase = new StaffPurchase();
  billCheck: { loading: boolean; error: string; bill: any } = { loading: false, error: '', bill: null };
  addPurchase(p?: StaffPurchase): void {
    this.purchase = p && p.stp_id
      ? Object.assign(new StaffPurchase(), p, { stp_date: this.toInputDate(p.stp_date), stp_month: (p.stp_month || '').substring(0, 7), stp_bill_no: p.stp_bill_no || '' })
      : Object.assign(new StaffPurchase(), { stp_date: this.day, stp_month: this.day.substring(0, 7) });
    this.billCheck = { loading: false, error: '', bill: null };
    $('#dcPurchaseModal').modal('show');
    setTimeout(() => $('#dcp_emp').val(this.purchase.stp_employee || '').trigger('change'));
  }
  onBillNoChange(): void { this.purchase.stp_bill_id = null; this.billCheck = { loading: false, error: '', bill: null }; }
  async findBill(): Promise<void> {
    const no = (this.purchase.stp_bill_no || '').trim();
    if (!no) { this.snackBarService.showError('Enter the bill number'); return; }
    this.billCheck = { loading: true, error: '', bill: null };
    const r = await this.qbizo.report('bill', { no });
    const h = r.ok ? r.sets?.[0]?.[0] : null;
    if (!r.ok) this.billCheck = { loading: false, error: r.message || 'Could not read the till', bill: null };
    else if (!h) this.billCheck = { loading: false, error: `Bill ${no} was not found in the till`, bill: null };
    else {
      this.billCheck = { loading: false, error: '', bill: h };
      this.purchase.stp_bill_id = +h.id;
      this.purchase.stp_amount = +(+h.total).toFixed(2);
      if (h.date) this.purchase.stp_date = String(h.date).substring(0, 10);
    }
  }
  savePurchase(): void {
    const p = this.purchase;
    if (!p.stp_employee) { this.snackBarService.showError('Select the staff member'); return; }
    if (!((p.stp_amount || 0) > 0)) { this.snackBarService.showError('Amount must be more than zero'); return; }
    p.stp_cre_by = this.currentUser.u_id;
    const body = Object.assign(new StaffPurchase(), p, { stp_month: p.stp_month ? p.stp_month + '-01' : null });
    this.istaffService.createOrUpdateStaffPurchase(body).subscribe((r: DbResult) => {
      if (r.id > 0) {
        this.snackBarService.showSuccess('Staff purchase saved');
        $('#dcPurchaseModal').modal('hide');
        this.idailyCashService.refresh();
      } else this.snackBarService.showError(r.message);
    }, (err: any) => this.staffError(err, 'createOrUpdateStaffPurchase'));
  }

  private staffError(err: any, action: string): void {
    if (err?.status === 403) this.snackBarService.showError('Only supervisors can enter salary advances and staff purchases');
    else this.log(action, err);
  }

  // ─── Open / close / edit a day ───────────────────────────
  /** open = opening count window; close = closing window (separate, only for a day already opened). */
  mode: 'open' | 'close' = 'open';

  openDay(): void {
    this.mode = 'open';
    const t = this.todayRow;
    if (t) { this.loadDay(t.dc_id, t.dc_shop, this.toInputDate(t.dc_date), true); return; }
    const shop = this.todayShop;
    this.loadDay(0, shop, this.day, true);
  }

  closeToday(): void {
    const t = this.todayRow;
    if (!t) { this.snackBarService.showError('Open the day first'); return; }
    this.onCloseRow(t);
  }

  onEdit(row: DailyCash): void {
    this.mode = 'open';
    this.loadDay(row.dc_id, row.dc_shop, this.toInputDate(row.dc_date), true);
  }

  onCloseRow(row: DailyCash): void {
    this.mode = 'close';
    this.loadDay(row.dc_id, row.dc_shop, this.toInputDate(row.dc_date), true);
  }

  reopen(): void {
    Swal.fire({
      title: 'Reopen this day?', text: 'The day goes back to open; close it again after your changes.',
      icon: 'question', showCancelButton: true, confirmButtonText: 'Reopen'
    }).then(r => { if (r.isConfirmed) this.save(false); });
  }

  private loadDay(id: number, shop: number, date: string | null, showModal: boolean): void {
    this.loadingDay = true;
    forkJoin({
      day: this.idailyCashService.getDailyCash(id, shop, date),
      banks: this.idailyCashService.getDailyCashBanks(id, shop, date),
    }).subscribe(
      ({ day, banks }) => {
        const wasNew = !this.dc.dc_id;
        day.dc_date = this.toInputDate(day.dc_date);
        this.dc = day;
        // Money book cash box balance before this day (null before the money book starts).
        this.bookCash = day.dc_opening_difference != null ? (day.dc_opening_cash || 0) - day.dc_opening_difference : null;
        this.banks = banks;
        // Close window: empty bank closings follow opening + what the account received today; no collection account yet → the shop's.
        this.autoBanks = new Set(this.mode === 'close' && day.dc_status !== 'Closed'
          ? banks.filter(b => b.dcb_closing_balance == null).map(b => b.dcb_account) : []);
        if (this.mode === 'close' && !day.dc_collection_account && this.collectionAccount && banks.some(b => b.dcb_account === this.collectionAccount)) {
          day.dc_collection_account = this.collectionAccount;
        }
        this.denoms = this.buildDenoms(day.dc_opening_denoms, day.dc_closing_denoms, day.dc_savings_denoms, day.dc_deposit_denoms);
        $('#dc_shop').val(day.dc_shop || 0).trigger('change');
        this.loadingDay = false;
        if (!showModal && wasNew && day.dc_id > 0) {
          this.snackBarService.showSuccess('This day is already recorded. The saved record has been loaded.');
        }
        if (showModal) $('#dailyCashModal').modal('show');
      },
      (error: any) => { this.loadingDay = false; this.log('getDailyCash', error); }
    );
  }

  onShopChange(value: any): void {
    const shop = +value || 0;
    if (this.loadingDay || shop === this.dc.dc_shop) return;
    this.dc.dc_shop = shop;
    if (!this.dc.dc_id && shop) this.loadDay(0, shop, this.dc.dc_date, false);
  }

  onDateChange(): void {
    if (!this.dc.dc_id && this.dc.dc_shop && this.dc.dc_date) this.loadDay(0, this.dc.dc_shop, this.dc.dc_date, false);
  }

  clearClosing(): void {
    this.denoms.forEach(r => { r.close = null; r.sav = null; r.dep = null; });
  }

  copyOpeningToClosing(): void {
    this.denoms.forEach(r => r.close = r.open || 0);
  }

  goToBankAccounts(): void {
    $('#dailyCashModal').modal('hide');
    this.router.navigate(['/bank-accounts']);
  }

  goToExpenses(): void {
    $('#dailyCashModal').modal('hide');
    this.router.navigate(['/expenses']);
  }

  goToPurchaseMoney(): void {
    $('#dailyCashModal').modal('hide');
    this.router.navigate(['/purchase-money']);
  }

  get stage(): 'new' | 'open' | 'closed' {
    if (!this.dc.dc_id) return 'new';
    return this.dc.dc_status === 'Closed' ? 'closed' : 'open';
  }

  get stageLabel(): string {
    return { new: 'New day', open: 'Open', closed: 'Closed' }[this.stage];
  }

  headerDateOf(d: string): string { return d ? format(new Date(d + 'T00:00:00'), 'EEEE, dd MMM yyyy') : ''; }

  get headerDate(): string {
    return this.dc.dc_date ? format(new Date(this.dc.dc_date + 'T00:00:00'), 'EEE, dd MMM yyyy') : '';
  }

  get savingsProgress(): number {
    const target = this.dc.dc_savings_target || 0;
    return target > 0 ? Math.min(100, ((this.dc.dc_savings || 0) / target) * 100) : 0;
  }

  // ─── Live calculations (mirrors createOrUpdateDailyCash) ─
  bookCash: number | null = null;
  /** Cash counted at day open − money book balance: posted to the cash box as Opening excess / shortage. */
  get openingDiff(): number | null { return this.bookCash == null ? null : Math.round((this.openingCash - this.bookCash) * 100) / 100; }

  get openingCash(): number {
    return this.denoms.reduce((s, r) => s + (r.open || 0) * r.d, 0);
  }

  get closingEntered(): boolean {
    return this.denoms.some(r => r.close != null);
  }

  /** Everything counted in the drawer at close, before notes are moved out. */
  get countedCash(): number | null {
    return this.closingEntered ? this.denoms.reduce((s, r) => s + (r.close || 0) * r.d, 0) : null;
  }

  /** Closing cash = what stays in the cash box after notes go to savings / the bank. */
  get closingCash(): number | null {
    return this.closingEntered ? this.denoms.reduce((s, r) => s + this.stays(r) * r.d, 0) : null;
  }

  // ─── Notes moved at close (to savings box / bank) ─────────
  stays(r: Denomination): number { return (r.close || 0) - (r.sav || 0) - (r.dep || 0); }
  get savingsNotes(): number { return this.denoms.reduce((s, r) => s + (r.sav || 0) * r.d, 0); }
  get depositNotes(): number { return this.denoms.reduce((s, r) => s + (r.dep || 0) * r.d, 0); }
  get canMoveSavings(): boolean { return this.dc.dc_savings_source === 'Cash'; }
  get moveRows(): Denomination[] {
    return this.denoms.filter(r => (r.close || 0) > 0 || (r.sav || 0) > 0 || (r.dep || 0) > 0);
  }

  /** Savings / deposit amounts follow the notes picked, when any are picked. */
  onMoveChange(): void {
    if (this.canMoveSavings && this.savingsNotes > 0) this.dc.dc_savings = this.savingsNotes;
    if (this.depositNotes > 0) this.dc.dc_bank_deposit = this.depositNotes;
  }

  /** Move the biggest notes to savings until the savings amount is reached. */
  pickSavingsNotes(): void {
    let left = this.dc.dc_savings || 0;
    this.denoms.forEach(r => {
      const free = (r.close || 0) - (r.dep || 0);
      const n = Math.max(0, Math.min(free, Math.floor(left / r.d + 1e-9)));
      r.sav = n || null;
      left = this.round(left - n * r.d);
    });
    if (left > 0) this.snackBarService.showError(`Not enough notes for the savings — ₹${left} short`);
    this.onMoveChange();
  }

  clearMoves(): void { this.denoms.forEach(r => { r.sav = null; r.dep = null; }); }

  get bankOpening(): number {
    return this.banks.reduce((s, b) => s + (b.dcb_opening_balance || 0), 0);
  }

  get bankClosing(): number | null {
    if (this.banks.length === 0 || this.banks.some(b => this.closingOf(b) == null)) return null;
    return this.banks.reduce((s, b) => s + (this.closingOf(b) || 0), 0);
  }

  get savingsFromCash(): number { return this.dc.dc_savings_source === 'Cash' ? (this.dc.dc_savings || 0) : 0; }
  get savingsFromBank(): number { return this.dc.dc_savings_source === 'Bank' ? (this.dc.dc_savings || 0) : 0; }
  get savingsToBank(): number {
    return this.banks.some(b => b.dcb_account === this.dc.dc_savings_account) ? (this.dc.dc_savings || 0) : 0;
  }

  get expectedCash(): number {
    return this.openingCash + (this.dc.dc_erp_cash || 0) - (this.dc.dc_expenses || 0)
      - (this.dc.dc_bank_deposit || 0) - this.savingsFromCash - (this.dc.dc_purchase_cash || 0) + (this.dc.dc_other_cash || 0);
  }

  get cashDifference(): number | null {
    return this.closingCash == null ? null : this.round(this.closingCash - this.expectedCash);
  }

  get savingsBankNet(): number { return this.savingsToBank - this.savingsFromBank; }

  get expectedBank(): number {
    return this.bankOpening + (this.dc.dc_erp_bank || 0) + (this.dc.dc_bank_deposit || 0)
      - (this.dc.dc_bank_expenses || 0) + this.savingsBankNet - (this.dc.dc_purchase_bank || 0) + (this.dc.dc_other_bank || 0);
  }

  get bankDifference(): number | null {
    return this.bankClosing == null ? null : this.round(this.bankClosing - this.expectedBank);
  }

  diffClass(v: number | null): string {
    if (v == null) return '';
    return v < 0 ? 'diff-short' : v > 0 ? 'diff-excess' : 'diff-ok';
  }

  diffLabel(v: number | null): string {
    if (v == null) return '';
    return v < 0 ? 'short' : v > 0 ? 'excess' : 'tallied';
  }

  // ─── Save / delete ───────────────────────────────────────
  save(closeDay: boolean): void {
    const d = this.dc;
    if (!d.dc_shop) { this.snackBarService.showError('Please select a shop'); return; }
    if (!d.dc_date) { this.snackBarService.showError('Please enter the date'); return; }
    if (this.denoms.some(r => (r.open || 0) < 0 || (r.close || 0) < 0 || (r.sav || 0) < 0 || (r.dep || 0) < 0)) {
      this.snackBarService.showError('Denomination counts cannot be negative'); return;
    }
    if (!this.canMoveSavings) this.denoms.forEach(r => r.sav = null);
    if ((this.savingsNotes > 0 || this.depositNotes > 0) && !this.closingEntered) {
      this.snackBarService.showError('Count the closing cash before moving notes'); return;
    }
    const over = this.denoms.find(r => this.stays(r) < 0);
    if (over) { this.snackBarService.showError(`More ₹${over.d} moved than counted in the drawer`); return; }
    this.onMoveChange();
    this.banks.forEach(b => { if (this.autoBanks.has(b.dcb_account)) b.dcb_closing_balance = this.expectedFor(b); });
    if ((d.dc_bank_deposit || 0) > 0 && !d.dc_deposit_account) {
      this.snackBarService.showError('Select the account the cash was deposited to'); return;
    }
    if ((d.dc_erp_bank || 0) > 0 && this.banks.length > 0 && !d.dc_collection_account) {
      this.snackBarService.showError('Select the account the card / UPI collections were received in'); return;
    }
    if ((d.dc_savings || 0) > 0 && d.dc_savings_source === 'Bank' && !d.dc_collection_account) {
      this.snackBarService.showError('Savings from bank are taken from the collection account — select it first'); return;
    }
    if (closeDay && !this.closingEntered) {
      this.snackBarService.showError('Enter the closing cash count before closing the day'); return;
    }
    if (closeDay && this.banks.some(b => b.dcb_closing_balance == null)) {
      this.snackBarService.showError('Enter the closing balance of every bank account'); return;
    }

    d.dc_opening_denoms = JSON.stringify(this.denoms.filter(r => (r.open || 0) > 0).map(r => ({ t: r.t, d: r.d, c: r.open })));
    d.dc_closing_denoms = this.closingEntered
      ? JSON.stringify(this.denoms.filter(r => this.stays(r) > 0).map(r => ({ t: r.t, d: r.d, c: this.stays(r) })))
      : null;
    d.dc_savings_denoms = JSON.stringify(this.denoms.filter(r => (r.sav || 0) > 0).map(r => ({ t: r.t, d: r.d, c: r.sav })));
    d.dc_deposit_denoms = JSON.stringify(this.denoms.filter(r => (r.dep || 0) > 0).map(r => ({ t: r.t, d: r.d, c: r.dep })));

    const wasClosed = this.stage === 'closed';
    const confirm = closeDay && !wasClosed && ((this.cashDifference || 0) !== 0 || (this.bankDifference || 0) !== 0)
      ? Swal.fire({
        title: 'Close the day with a difference?',
        html: `Cash difference: <b>${this.money(this.cashDifference)}</b><br>Bank difference: <b>${this.money(this.bankDifference)}</b>`,
        icon: 'warning', showCancelButton: true, confirmButtonText: 'Close Day'
      }).then(r => r.isConfirmed)
      : Promise.resolve(true);

    confirm.then(ok => {
      if (!ok) return;
      this.idailyCashService.createOrUpdateDailyCash(d, this.banks, closeDay, this.currentUser.u_id).subscribe(
        (result: DbResult) => {
          if (result.message?.startsWith('Success —')) {
            this.snackBarService.showError(result.message);
            this.idailyCashService.refresh();
          } else if (result.message === 'Success') {
            this.snackBarService.showSuccess(wasClosed ? (closeDay ? 'Saved' : 'Day reopened')
              : closeDay ? 'Day closed' : this.mode === 'open' && !d.dc_id ? 'Day opened' : 'Saved');
            this.idailyCashService.refresh();
            $('#dailyCashModal').modal('hide');
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('createOrUpdateDailyCash', error)
      );
    });
  }

  onDelete(row: DailyCash): void {
    Swal.fire({
      title: 'Delete daily cash record?',
      text: `${row.dc_shop_name} — ${this.fmtDate(row.dc_date)}`,
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.idailyCashService.deleteDailyCash(row.dc_id).subscribe(
        (result: DbResult) => {
          if (result.message === 'Success') {
            this.snackBarService.showSuccess('Successfully Removed');
            this.idailyCashService.refresh();
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('deleteDailyCash', error)
      );
    });
  }

  // ─── Grid helpers ────────────────────────────────────────
  onGridModelUpdated() {
    this.cashGrid?.api?.autoSizeAllColumns();
  }

  onExport() {
    this.cashGrid?.api?.exportDataAsCsv({ fileName: 'daily-cash.csv' });
  }

  private diffCellStyle(p: any): any {
    const base = { textAlign: 'right', fontWeight: 'bold' };
    if (p.node.rowPinned || p.value == null) return base;
    const color = p.value < 0 ? '#dc3545' : p.value > 0 ? '#fd7e14' : '#28a745';
    return { ...base, color };
  }

  private buildDenoms(openingJson: string | null, closingJson: string | null,
    savingsJson: string | null = null, depositJson: string | null = null): Denomination[] {
    const parse = (json: string | null): { t: string; d: number; c: number }[] | null => {
      if (!json) return null;
      try { return JSON.parse(json); } catch { return null; }
    };
    const open = parse(openingJson) || [];
    const close = parse(closingJson);
    const sav = parse(savingsJson) || [];
    const dep = parse(depositJson) || [];
    const of = (list: { t: string; d: number; c: number }[], x: { t: string; d: number }) =>
      list.find(o => o.t === x.t && +o.d === x.d)?.c ?? 0;
    // Closing is saved as what stayed in the cash box; the drawer count adds back the notes moved out.
    return DENOMINATIONS.map(x => ({
      t: x.t,
      d: x.d,
      open: open.find(o => o.t === x.t && +o.d === x.d)?.c ?? null,
      close: close ? of(close, x) + of(sav, x) + of(dep, x) : null,
      sav: of(sav, x) || null,
      dep: of(dep, x) || null,
    }));
  }

  private round(v: number): number { return Math.round(v * 100) / 100; }

  private money(value: any): string {
    return value != null ? Number(value).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : '';
  }

  private fmtDate(value: any): string {
    return value ? format(new Date(value), 'dd MMM yyyy (EEE)') : '';
  }

  private toInputDate(value: any): string | null {
    return value ? String(value).substring(0, 10) : null;
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
