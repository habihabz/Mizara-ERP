import { Component, OnInit, ViewChild } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { Location } from '@angular/common';
import { firstValueFrom } from 'rxjs';
import { ColDef, DomLayoutType, RowClassParams, RowClickedEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format } from 'date-fns';
import Swal from 'sweetalert2';
import { User } from '../../models/user.model';
import { Employee } from '../../models/employee.model';
import { Shop } from '../../models/shop.model';
import { BankAccount } from '../../models/bank-account.model';
import { DbResult } from '../../models/dbresult.model';
import { SalaryAddition, SalaryAdvance, SalaryReleaseInput, SalarySheetRow, StaffPurchase, StaffSalaryFilter } from '../../models/staff-salary.model';
import { IuserService } from '../../services/iuser.service';
import { IEmployeeService } from '../../services/iemployee.service';
import { IShopService } from '../../services/ishop.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { IStaffSalaryService } from '../../services/istaff-salary.service';
import { IMoneyBookService } from '../../services/imoney-book.service';
import { MoneyPot, NoteCount, CASH_POT_TYPES } from '../../models/money-book.model';
import { DENOMINATIONS } from '../../models/daily-cash.model';
import { QbizoService } from '../../services/qbizo.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { advancePayProblem } from '../../directives/advance-pay.component';
import { ActionRendererComponent } from '../../directives/action.renderer';
declare var $: any;

type Tab = 'sheet' | 'advances' | 'purchases' | 'additions';

/** Gross pay by pay type — same rule as dbo.getSalarySheet (and the mobile Salary screen). */
export function grossPay(payType: string, rate: number, days: number, hours: number): number {
  if (payType === 'Daily') return +(days * rate).toFixed(2);
  if (payType === 'Hourly') return +(hours * rate).toFixed(2);
  return +(+rate || 0).toFixed(2);
}

/**
 * HR > Salary Sheet / Salary Advances / Staff Purchases / Incentives & Bonus (one page, four tabs; route data `tab`).
 *  * Salary sheet: per staff member for a month — gross (Fixed salary, Daily days x rate, Hourly hours x rate)
 *    plus incentives and bonus, minus advances and staff purchases = net to pay.
 *  * Staff purchases link to the till (Qbizo) bill by its number; "View bill" opens the bill with its lines.
 */
@Component({
  selector: 'app-staff-salary',
  templateUrl: './staff-salary.component.html',
  styleUrls: ['./staff-salary.component.css']
})
export class StaffSalaryComponent implements OnInit {
  pageLink = 'salary-sheet';
  tab: Tab = 'sheet';
  readonly tabs: { key: Tab; label: string; link: string; icon: string }[] = [
    { key: 'sheet', label: 'Salary Sheet', link: 'salary-sheet', icon: 'fa-calculator' },
    { key: 'advances', label: 'Salary Advances', link: 'salary-advances', icon: 'fa-hand-o-right' },
    { key: 'purchases', label: 'Staff Purchases', link: 'staff-purchases', icon: 'fa-shopping-bag' },
    { key: 'additions', label: 'Incentives & Bonus', link: 'salary-additions', icon: 'fa-gift' },
  ];

  currentUser: User = new User();
  filter: StaffSalaryFilter = new StaffSalaryFilter();
  employees: Employee[] = [];
  shops: Shop[] = [];
  banks: BankAccount[] = [];
  loading = false;

  sheet: SalarySheetRow[] = [];
  advances: SalaryAdvance[] = [];
  purchases: StaffPurchase[] = [];
  sheetTotals: any[] = [];
  advanceTotals: any[] = [];
  purchaseTotals: any[] = [];
  additions: SalaryAddition[] = [];
  additionTotals: any[] = [];
  addition: SalaryAddition = new SalaryAddition();

  advance: SalaryAdvance = new SalaryAdvance();
  purchase: StaffPurchase = new StaffPurchase();
  billCheck: { loading: boolean; error: string; bill: any | null } = { loading: false, error: '', bill: null };

  // staff member detail (salary sheet row)
  detail: SalarySheetRow | null = null;
  detailAdvances: SalaryAdvance[] = [];
  detailPurchases: StaffPurchase[] = [];
  detailAdditions: SalaryAddition[] = [];

  // bill viewer
  bill: any = null;
  billLines: any[] = [];
  billLoading = false;
  billError = '';

  // release / payslip
  release: SalaryReleaseInput = this.blankRelease();
  releasing = false;
  /** Paid from: 'P<pot id>' (money book pot) or 'B<bank account id>'. */
  payFrom = '';
  pots: MoneyPot[] = [];
  potNotes: { mp_id: number; t: string; d: number; c: number }[] = [];
  noteRows: NoteCount[] = [];
  /** Bank / my own money: amount paid. Cash pots: the notes' total. */
  payAmount: number | null = null;
  slip: any = null;
  slipAdvances: any[] = [];
  slipPurchases: any[] = [];
  slipAdditions: any[] = [];
  slipLoading = false;

  domLayout: DomLayoutType = 'autoHeight';
  defaultColDef = { sortable: true, filter: true, resizable: true };
  components = { actionRenderer: ActionRendererComponent };

  @ViewChild('sheetGrid') sheetGrid?: AgGridAngular;

  constructor(
    iuserService: IuserService,
    private route: ActivatedRoute,
    private router: Router,
    private location: Location,
    private api: IStaffSalaryService,
    private employeeService: IEmployeeService,
    private shopService: IShopService,
    private bankService: IBankAccountService,
    private moneyBook: IMoneyBookService,
    public qbizo: QbizoService,
    private snack: SnackBarService,
    private errorLog: IErrorLogService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  ngOnInit(): void {
    this.tab = (this.route.snapshot.data['tab'] as Tab) || 'sheet';
    this.filter.month = format(new Date(), 'yyyy-MM');
    this.employeeService.getEmployees().subscribe(d => this.employees = d, e => this.log('getEmployees', e));
    this.shopService.getShops().subscribe(d => this.shops = d, e => this.log('getShops', e));
    this.bankService.getBankAccounts(0).subscribe(d => this.banks = d.filter(b => b.ba_active_yn === 'Y'), e => this.log('getBankAccounts', e));
    this.load();
  }

  get tabLabel(): string { return this.tabs.find(t => t.key === this.tab)?.label || ''; }
  get activeEmployees(): Employee[] { return this.employees.filter(e => e.e_active_yn === 'Y'); }

  setTab(t: Tab) {
    if (this.tab === t) return;
    this.tab = t;
    this.location.replaceState('/' + this.tabs.find(x => x.key === t)!.link);
    this.load();
  }

  async load() {
    this.loading = true;
    try {
      if (this.tab === 'sheet') {
        this.sheet = await firstValueFrom(this.api.getSalarySheet(this.filter));
        const s = (k: keyof SalarySheetRow) => this.sheet.reduce((a, r) => a + (+(r[k] ?? 0) || 0), 0);
        this.sheetTotals = this.sheet.length ? [{ ss_employee_name: 'Total', ss_days: s('ss_days'), ss_hours: s('ss_hours'), ss_gross: s('ss_gross'),
          ss_incentives: s('ss_incentives'), ss_bonus: s('ss_bonus'), ss_advances: s('ss_advances'), ss_purchases: s('ss_purchases'), ss_net: s('ss_net') }] : [];
      } else if (this.tab === 'advances') {
        this.advances = await firstValueFrom(this.api.getSalaryAdvances(this.filter));
        this.advanceTotals = this.advances.length ? [{ sa_employee_name: 'Total', sa_amount: this.advances.reduce((a, r) => a + (+r.sa_amount! || 0), 0) }] : [];
      } else if (this.tab === 'additions') {
        this.additions = await firstValueFrom(this.api.getSalaryAdditions(this.filter));
        const sum = (t?: string) => this.additions.filter(r => !t || r.sad_type === t).reduce((a, r) => a + (+r.sad_amount! || 0), 0);
        this.additionTotals = this.additions.length ? [{ sad_employee_name: 'Total', sad_amount: sum(),
          sad_remarks: `Incentives ${this.money(sum('Incentive'))} · Bonus ${this.money(sum('Bonus'))}` }] : [];
      } else {
        this.purchases = await firstValueFrom(this.api.getStaffPurchases(this.filter));
        this.purchaseTotals = this.purchases.length ? [{ stp_employee_name: 'Total', stp_amount: this.purchases.reduce((a, r) => a + (+r.stp_amount! || 0), 0) }] : [];
      }
    } catch (e: any) {
      this.log('load ' + this.tab, e);
      this.snack.showError(e?.error?.message || 'Could not load the data');
    } finally {
      this.loading = false;
    }
  }

  // ───────────── grids ─────────────
  getRowStyle = (p: RowClassParams): any => p.node.rowPinned ? { background: '#669999', color: '#fff', fontWeight: 'bold' } : undefined;

  private money = (v: any) => v == null || v === '' ? '' : (+v).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  private num = (v: any, d = 2) => v == null || v === '' ? '' : (+v).toLocaleString('en-IN', { maximumFractionDigits: d });
  private right = { textAlign: 'right' };

  private actions(edit: (d: any) => void, del: (d: any) => void): ColDef[] {
    return [
      { headerName: 'Edit', width: 90, sortable: false, filter: false, cellRenderer: 'actionRenderer',
        cellRendererParams: { name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-edit', onEdit: edit } },
      { headerName: 'Delete', width: 100, sortable: false, filter: false, cellRenderer: 'actionRenderer',
        cellRendererParams: { name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: del } },
    ];
  }

  sheetCols: ColDef[] = [
    { headerName: 'Code', field: 'ss_employee_code', width: 90 },
    { headerName: 'Staff', field: 'ss_employee_name', minWidth: 160, flex: 1 },
    { headerName: 'Shop', field: 'ss_shop_name', width: 110 },
    { headerName: 'Pay type', field: 'ss_pay_type', width: 95 },
    { headerName: 'Rate', field: 'ss_rate', width: 100, cellStyle: this.right, valueFormatter: p => p.node?.rowPinned ? '' : this.money(p.value) + (p.data?.ss_pay_type === 'Daily' ? ' /d' : p.data?.ss_pay_type === 'Hourly' ? ' /h' : '') },
    { headerName: 'Days', field: 'ss_days', width: 75, cellStyle: this.right },
    { headerName: 'Hours', field: 'ss_hours', width: 85, cellStyle: this.right, valueFormatter: p => this.num(p.value) },
    { headerName: 'Gross', field: 'ss_gross', width: 115, cellStyle: { textAlign: 'right', fontWeight: 'bold' }, valueFormatter: p => this.money(p.value) },
    { headerName: 'Incentives', field: 'ss_incentives', width: 110, cellStyle: p => ({ textAlign: 'right', color: p.node.rowPinned ? '#fff' : '#1e7e34' }), valueFormatter: p => +p.value ? '+' + this.money(p.value) : '' },
    { headerName: 'Bonus', field: 'ss_bonus', width: 105, cellStyle: p => ({ textAlign: 'right', color: p.node.rowPinned ? '#fff' : '#1e7e34' }), valueFormatter: p => +p.value ? '+' + this.money(p.value) : '' },
    { headerName: 'Advances', field: 'ss_advances', width: 110, cellStyle: p => ({ textAlign: 'right', color: p.node.rowPinned ? '#fff' : '#c82333' }), valueFormatter: p => +p.value ? '−' + this.money(p.value) : '' },
    { headerName: 'Purchases', field: 'ss_purchases', width: 110, cellStyle: p => ({ textAlign: 'right', color: p.node.rowPinned ? '#fff' : '#c82333' }), valueFormatter: p => +p.value ? '−' + this.money(p.value) : '' },
    { headerName: 'Net to pay', field: 'ss_net', width: 125, cellStyle: p => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : (+p.value < 0 ? '#c82333' : '#1e7e34') }), valueFormatter: p => this.money(p.value) },
    { headerName: 'Status', field: 'ss_release_id', width: 130, filter: false, valueGetter: p => p.node?.rowPinned ? '' : (p.data.ss_release_id ? 'Paid ' + this.date(p.data.ss_paid_date) : 'Not released'),
      cellStyle: p => p.node.rowPinned ? null : ({ color: p.data.ss_release_id ? '#1e7e34' : '#856404', fontWeight: p.data.ss_release_id ? 'bold' : 'normal' }) },
    { headerName: 'Note', width: 170, sortable: false, filter: false, valueGetter: p => p.node?.rowPinned ? '' :
        p.data.ss_open_days ? `${p.data.ss_open_days} day(s) without end time` : (+p.data.ss_net < 0 ? 'Staff owes the shop' : '') },
  ];

  advanceCols: ColDef[] = [
    { headerName: 'Date', field: 'sa_date', width: 110, valueFormatter: p => this.date(p.value) },
    { headerName: 'Salary month', field: 'sa_month', width: 120, valueFormatter: p => this.monthName(p.value) },
    { headerName: 'Staff', field: 'sa_employee_name', minWidth: 160, flex: 1 },
    { headerName: 'Amount', field: 'sa_amount', width: 120, cellStyle: { textAlign: 'right', fontWeight: 'bold' }, valueFormatter: p => this.money(p.value) },
    { headerName: 'Paid by', field: 'sa_payment_mode', width: 95 },
    { headerName: 'Paid from', field: 'sa_account_name', width: 140, valueGetter: p => p.data?.sa_account_name || p.data?.sa_pot_name || '' },
    { headerName: 'Remarks', field: 'sa_remarks', minWidth: 150, flex: 1 },
    { headerName: 'Entered by', field: 'sa_cre_by_name', width: 110 },
    ...this.actions(d => this.editAdvance(d), d => this.deleteAdvance(d)),
  ];

  purchaseCols: ColDef[] = [
    { headerName: 'Date', field: 'stp_date', width: 110, valueFormatter: p => this.date(p.value) },
    { headerName: 'Salary month', field: 'stp_month', width: 120, valueFormatter: p => this.monthName(p.value) },
    { headerName: 'Staff', field: 'stp_employee_name', minWidth: 160, flex: 1 },
    { headerName: 'Bill no', field: 'stp_bill_no', width: 130,
      cellRenderer: (p: any) => p.node.rowPinned || !p.value ? (p.value || '') : `<a href="javascript:void(0)" class="ss-bill-link"><i class="fa fa-file-text-o"></i> ${this.esc(p.value)}</a>`,
      onCellClicked: p => { if (!p.node.rowPinned && p.data?.stp_bill_no) this.openBill(p.data.stp_bill_id, p.data.stp_bill_no); } },
    { headerName: 'Amount', field: 'stp_amount', width: 120, cellStyle: { textAlign: 'right', fontWeight: 'bold' }, valueFormatter: p => this.money(p.value) },
    { headerName: 'Remarks', field: 'stp_remarks', minWidth: 150, flex: 1 },
    { headerName: 'Entered by', field: 'stp_cre_by_name', width: 110 },
    ...this.actions(d => this.editPurchase(d), d => this.deletePurchase(d)),
  ];

  additionCols: ColDef[] = [
    { headerName: 'Date', field: 'sad_date', width: 110, valueFormatter: p => this.date(p.value) },
    { headerName: 'Salary month', field: 'sad_month', width: 120, valueFormatter: p => this.monthName(p.value) },
    { headerName: 'Staff', field: 'sad_employee_name', minWidth: 160, flex: 1 },
    { headerName: 'Type', field: 'sad_type', width: 105,
      cellStyle: p => p.node.rowPinned ? null : ({ color: p.value === 'Bonus' ? '#6f42c1' : '#1e7e34', fontWeight: 'bold' }) },
    { headerName: 'Amount', field: 'sad_amount', width: 120, cellStyle: { textAlign: 'right', fontWeight: 'bold' }, valueFormatter: p => this.money(p.value) },
    { headerName: 'Remarks', field: 'sad_remarks', minWidth: 150, flex: 1 },
    { headerName: 'Entered by', field: 'sad_cre_by_name', width: 110 },
    ...this.actions(d => this.editAddition(d), d => this.deleteAddition(d)),
  ];

  onSheetRowClicked(e: RowClickedEvent) {
    if (e.node.rowPinned || !e.data) return;
    this.openDetail(e.data as SalarySheetRow);
  }

  async openDetail(r: SalarySheetRow) {
    this.detail = r;
    this.startRelease(r);
    this.detailAdvances = [];
    this.detailPurchases = [];
    this.detailAdditions = [];
    $('#ssDetailModal').modal('show');
    const f = { employee: r.ss_employee, shop: 0, month: r.ss_month };
    try {
      [this.detailAdvances, this.detailPurchases, this.detailAdditions] = await Promise.all([
        firstValueFrom(this.api.getSalaryAdvances(f)), firstValueFrom(this.api.getStaffPurchases(f)), firstValueFrom(this.api.getSalaryAdditions(f))]);
    } catch (e: any) { this.log('openDetail', e); }
  }

  // ───────────── advances ─────────────
  newAdvance(employee = 0) {
    this.advance = new SalaryAdvance();
    this.advance.sa_employee = employee || this.filter.employee || 0;
    this.advance.sa_date = format(new Date(), 'yyyy-MM-dd');
    this.advance.sa_month = this.filter.month || format(new Date(), 'yyyy-MM');
    $('#ssAdvanceModal').modal('show');
  }

  editAdvance(d: SalaryAdvance) {
    this.advance = { ...d, sa_date: this.date(d.sa_date), sa_month: (d.sa_month || '').substring(0, 7) };
    $('#ssAdvanceModal').modal('show');
  }

  saveAdvance() {
    const a = this.advance;
    if (!a.sa_employee) return this.snack.showError('Please select a staff member');
    if (!a.sa_date) return this.snack.showError('Please enter the date');
    const problem = advancePayProblem(a);
    if (problem) return this.snack.showError(problem);
    a.sa_cre_by = this.currentUser.u_id;
    const body = { ...a, sa_month: a.sa_month ? a.sa_month + '-01' : null };
    this.api.createOrUpdateSalaryAdvance(body).subscribe((r: DbResult) => this.afterSave(r, '#ssAdvanceModal'), e => this.saveError('saveAdvance', e));
  }

  deleteAdvance(d: SalaryAdvance) {
    this.confirmDelete('Delete this advance?', `${d.sa_employee_name} — ${this.money(d.sa_amount)} on ${this.date(d.sa_date)}`, () =>
      this.api.deleteSalaryAdvance(d.sa_id).subscribe(r => this.afterSave(r), e => this.saveError('deleteAdvance', e)));
  }

  // ───────────── incentives & bonus ─────────────
  newAddition(employee = 0, type: 'Incentive' | 'Bonus' = 'Incentive') {
    this.addition = new SalaryAddition();
    this.addition.sad_type = type;
    this.addition.sad_employee = employee || this.filter.employee || 0;
    this.addition.sad_date = format(new Date(), 'yyyy-MM-dd');
    this.addition.sad_month = this.filter.month || format(new Date(), 'yyyy-MM');
    $('#ssAdditionModal').modal('show');
  }

  editAddition(d: SalaryAddition) {
    this.addition = { ...d, sad_date: this.date(d.sad_date), sad_month: (d.sad_month || '').substring(0, 7) };
    $('#ssAdditionModal').modal('show');
  }

  saveAddition() {
    const a = this.addition;
    if (!a.sad_employee) return this.snack.showError('Please select a staff member');
    if (!a.sad_date) return this.snack.showError('Please enter the date');
    if (!(+(a.sad_amount || 0) > 0)) return this.snack.showError('Amount must be more than zero');
    a.sad_cre_by = this.currentUser.u_id;
    const body = { ...a, sad_month: a.sad_month ? a.sad_month + '-01' : null };
    this.api.createOrUpdateSalaryAddition(body).subscribe((r: DbResult) => this.afterSave(r, '#ssAdditionModal'), e => this.saveError('saveAddition', e));
  }

  deleteAddition(d: SalaryAddition) {
    this.confirmDelete(`Delete this ${(d.sad_type || '').toLowerCase()}?`, `${d.sad_employee_name} — ${this.money(d.sad_amount)} for ${this.monthName(d.sad_month)}`, () =>
      this.api.deleteSalaryAddition(d.sad_id).subscribe(r => this.afterSave(r), e => this.saveError('deleteAddition', e)));
  }

  // ───────────── staff purchases ─────────────
  newPurchase(employee = 0) {
    this.purchase = new StaffPurchase();
    this.purchase.stp_employee = employee || this.filter.employee || 0;
    this.purchase.stp_date = format(new Date(), 'yyyy-MM-dd');
    this.purchase.stp_month = this.filter.month || format(new Date(), 'yyyy-MM');
    this.billCheck = { loading: false, error: '', bill: null };
    $('#ssPurchaseModal').modal('show');
  }

  editPurchase(d: StaffPurchase) {
    this.purchase = { ...d, stp_date: this.date(d.stp_date), stp_month: (d.stp_month || '').substring(0, 7), stp_bill_no: d.stp_bill_no || '' };
    this.billCheck = { loading: false, error: '', bill: null };
    $('#ssPurchaseModal').modal('show');
  }

  onBillNoChange() {
    this.purchase.stp_bill_id = null;
    this.billCheck = { loading: false, error: '', bill: null };
  }

  /** Looks the bill up in the till; fills the amount and date from it. */
  async findBill() {
    const no = (this.purchase.stp_bill_no || '').trim();
    if (!no) return this.snack.showError('Enter the bill number');
    this.billCheck = { loading: true, error: '', bill: null };
    const r = await this.qbizo.report('bill', { no });
    const h = r.ok ? r.sets?.[0]?.[0] : null;
    if (!r.ok) this.billCheck = { loading: false, error: r.message || 'Could not read the till', bill: null };
    else if (!h) this.billCheck = { loading: false, error: `Bill ${no} was not found in the till`, bill: null };
    else {
      this.billCheck = { loading: false, error: '', bill: h };
      this.purchase.stp_bill_id = +h.id;
      this.purchase.stp_amount = +(+h.total).toFixed(2);
      // bill date only; the salary month to deduct from stays as chosen (the month being worked on)
      if (h.date) this.purchase.stp_date = h.date;
    }
  }

  savePurchase() {
    const p = this.purchase;
    if (!p.stp_employee) return this.snack.showError('Please select a staff member');
    if (!p.stp_date) return this.snack.showError('Please enter the date');
    if (!(+(p.stp_amount || 0) > 0)) return this.snack.showError('Amount must be more than zero');
    p.stp_cre_by = this.currentUser.u_id;
    const body = { ...p, stp_month: p.stp_month ? p.stp_month + '-01' : null };
    this.api.createOrUpdateStaffPurchase(body).subscribe((r: DbResult) => this.afterSave(r, '#ssPurchaseModal'), e => this.saveError('savePurchase', e));
  }

  deletePurchase(d: StaffPurchase) {
    this.confirmDelete('Delete this staff purchase?', `${d.stp_employee_name} — ${this.money(d.stp_amount)}${d.stp_bill_no ? ' (bill ' + d.stp_bill_no + ')' : ''}`, () =>
      this.api.deleteStaffPurchase(d.stp_id).subscribe(r => this.afterSave(r), e => this.saveError('deletePurchase', e)));
  }

  // ───────────── bill viewer ─────────────
  async openBill(id: number | null, no: string) {
    this.bill = null;
    this.billLines = [];
    this.billError = '';
    this.billLoading = true;
    $('#ssBillModal').modal('show');
    const r = await this.qbizo.report('bill', id ? { id } : { no });
    this.billLoading = false;
    if (!r.ok) { this.billError = r.message || 'Could not read the till'; return; }
    this.bill = r.sets?.[0]?.[0] || null;
    this.billLines = r.sets?.[1] || [];
    if (!this.bill) this.billError = `Bill ${no} was not found in the till`;
  }

  // ───────────── release / payslip ─────────────
  private blankRelease(r?: SalarySheetRow): SalaryReleaseInput {
    return { employee: r?.ss_employee || 0, month: r?.ss_month || '', paid_mode: 'Cash', account: null,
      paid_date: format(new Date(), 'yyyy-MM-dd'), remarks: '', pot: null, denoms: null, amount: null, net: null, extra_type: null };
  }

  /** New release form: the shop's pots and the notes they hold now (every shop's when the staff member has no shop). */
  private startRelease(r: SalarySheetRow) {
    this.release = this.blankRelease(r);
    this.payFrom = '';
    this.pots = [];
    this.potNotes = [];
    this.noteRows = DENOMINATIONS.map(x => ({ t: x.t, d: x.d, c: null }));
    this.payAmount = +r.ss_net > 0 ? +r.ss_net : 0;
    if (r.ss_release_id || +r.ss_net < 0) return;
    const shop = r.ss_shop || 0;
    const still = () => this.detail?.ss_employee === r.ss_employee;
    this.moneyBook.getMoneyPots(shop).subscribe(d => {
      if (!still()) return;
      this.pots = d.filter(p => p.mp_type !== 'Bank');
      const box = this.pots.find(p => p.mp_type === 'Cash');
      if (!this.payFrom && shop && box) this.payFrom = 'P' + box.mp_id;
    }, e => { this.log('getMoneyPots', e); this.snack.showError('Could not load the money book pots'); });
    this.moneyBook.getMoneyNotes(shop).subscribe(d => {
      if (still()) this.potNotes = (d?.rows || []).map((x: any) => ({ mp_id: +x.mp_id, t: x.t, d: +x.d, c: +x.c }));
    }, e => this.log('getMoneyNotes', e));
  }

  get payPot(): MoneyPot | undefined { return this.pots.find(p => 'P' + p.mp_id === this.payFrom); }
  /** Cash pots are paid by counting notes. */
  get payByNotes(): boolean { return !!this.payPot && CASH_POT_TYPES.includes(this.payPot.mp_type); }
  get nothingToPay(): boolean { return +(this.detail?.ss_net ?? 0) < 0; }
  /** The shop's default bank account comes first. */
  get payBanks(): BankAccount[] {
    const def = this.shops.find(s => s.s_id === this.detail?.ss_shop)?.s_bank_account;
    return [...this.banks].sort((a, b) => +(b.ba_id === def) - +(a.ba_id === def));
  }
  potLabel(p: MoneyPot): string {
    return (p.mp_type === 'Owner' ? 'My own money (owner)' : `${p.mp_name} — ₹${this.money(p.mp_balance)}`)
      + (this.detail?.ss_shop ? '' : ` · ${p.mp_shop_name}`);
  }
  get notesTotal(): number { return this.noteRows.reduce((s, r) => s + (r.c || 0) * r.d, 0); }
  get amountPaid(): number { return this.nothingToPay ? 0 : this.payByNotes ? this.notesTotal : +(this.payAmount || 0); }
  /** Paid − net: more = added as incentive or bonus (asked on release), less = still to pay. */
  get payDiff(): number { return Math.round((this.amountPaid - +(this.detail?.ss_net ?? 0)) * 100) / 100; }
  /** How many of a note the chosen pot holds (money book "Notes in hand"); null = not known. */
  haveOf(r: NoteCount): number | null {
    const own = this.potNotes.filter(n => n.mp_id === this.payPot?.mp_id);
    return own.length ? own.filter(n => n.t === r.t && n.d === r.d).reduce((s, n) => s + n.c, 0) : null;
  }
  tooMany(r: NoteCount): boolean { const h = this.haveOf(r); return h !== null && (r.c || 0) > h; }
  notesLine(json: string | null | undefined): string {
    try { return (JSON.parse(json || '[]') as NoteCount[]).map(r => `${+r.d}${r.t === 'C' ? ' coin' : ''} × ${r.c}`).join(' · '); } catch { return ''; }
  }

  private payProblem(): string | null {
    if (this.nothingToPay) return null;
    if (!this.payFrom) return 'Please choose where the salary is paid from';
    if (this.payByNotes && this.noteRows.some(r => (r.c || 0) < 0 || !Number.isInteger(r.c || 0))) return 'Note counts must be whole numbers';
    if (this.payDiff < 0) return this.payByNotes && !this.notesTotal ? 'Please enter the notes paid'
      : `${this.payByNotes ? 'The notes' : 'The amount paid'} (₹${this.money(this.amountPaid)}) ${this.payByNotes ? 'are' : 'is'} ₹${this.money(-this.payDiff)} less than the net salary`;
    return null;
  }

  get detailReleased(): boolean { return !!this.detail?.ss_release_id; }

  async releaseSalary() {
    const d = this.detail, r = this.release;
    if (!d) return;
    const problem = this.payProblem();
    if (problem) return this.snack.showError(problem);
    const bank = this.payFrom.startsWith('B');
    r.paid_mode = bank ? 'Bank' : 'Cash';
    r.account = bank ? +this.payFrom.substring(1) : null;
    r.pot = this.payPot?.mp_id ?? null;
    const notes = this.noteRows.filter(n => (n.c || 0) > 0).map(n => ({ t: n.t, d: n.d, c: n.c }));
    r.denoms = this.payByNotes && notes.length ? JSON.stringify(notes) : null;
    r.amount = this.amountPaid;
    r.net = +d.ss_net;
    const extra = this.nothingToPay ? 0 : this.payDiff;
    r.extra_type = null;
    if (extra > 0) {
      const ask = await Swal.fire({ title: `₹${this.money(extra)} more than the salary`, icon: 'question',
        text: `Net ${this.money(d.ss_net)}, paid ${this.money(r.amount)}. Add the extra to incentive or bonus?`,
        showCancelButton: true, showDenyButton: true, confirmButtonText: 'Incentive', denyButtonText: 'Bonus', denyButtonColor: '#669999' });
      if (!ask.isConfirmed && !ask.isDenied) return;
      r.extra_type = ask.isConfirmed ? 'Incentive' : 'Bonus';
    }
    const ok = await Swal.fire({ title: 'Release this salary?', icon: 'question', showCancelButton: true, confirmButtonText: 'Release',
      text: `${d.ss_employee_name} — ${this.monthName(d.ss_month)}: net ${this.money(d.ss_net)}, paid ${this.money(r.amount)}.${extra > 0 ? ` The extra ${this.money(extra)} is added as ${r.extra_type!.toLowerCase()}.` : ''} The month is then locked and the staff member can see the payslip.` });
    if (!ok.isConfirmed) return;
    this.releasing = true;
    this.api.releaseSalary(r).subscribe(async res => {
      this.releasing = false;
      if (res.id > 0) {
        this.snack.showSuccess(res.message);
        await this.load();
        const row = this.sheet.find(x => x.ss_employee === d.ss_employee);
        if (row) await this.openDetail(row); else this.detail = d;
      } else this.snack.showError(res.message);
    }, e => { this.releasing = false; this.saveError('releaseSalary', e); });
  }

  async unreleaseSalary() {
    const d = this.detail;
    if (!d?.ss_release_id) return;
    const ok = await Swal.fire({ title: 'Undo the release?', icon: 'warning', showCancelButton: true, confirmButtonText: 'Undo release', confirmButtonColor: '#d33',
      text: `${d.ss_employee_name} — ${this.monthName(d.ss_month)}. The payslip is removed and the month can be edited again.` });
    if (!ok.isConfirmed) return;
    this.api.unreleaseSalary(d.ss_release_id).subscribe(async res => {
      if (res.id > 0) {
        this.snack.showSuccess(res.message);
        await this.load();
        await this.openDetail(this.sheet.find(x => x.ss_employee === d.ss_employee) || { ...d, ss_release_id: null });
      } else this.snack.showError(res.message);
    }, e => this.saveError('unreleaseSalary', e));
  }

  async openSlip(id: number | null | undefined) {
    if (!id) return;
    this.slip = null; this.slipAdvances = []; this.slipPurchases = []; this.slipAdditions = []; this.slipLoading = true;
    $('#ssSlipModal').modal('show');
    try {
      const r = await firstValueFrom(this.api.getSalarySlip(id));
      this.slip = r?.slip || null; this.slipAdvances = r?.advances || []; this.slipPurchases = r?.purchases || []; this.slipAdditions = r?.additions || [];
      if (!this.slip) this.snack.showError('Payslip not found');
    } catch (e: any) { this.log('getSalarySlip', e); this.snack.showError(e?.error?.message || 'Could not load the payslip'); }
    finally { this.slipLoading = false; }
  }

  /** Prints only the payslip (new window with its HTML). */
  printSlip() {
    const el = document.getElementById('ssSlipBody');
    if (!el) return;
    const w = window.open('', '_blank', 'width=800,height=900');
    if (!w) return this.snack.showError('Allow pop-ups to print the payslip');
    w.document.write(`<html><head><title>Payslip</title><style>body{font-family:Arial,sans-serif;font-size:13px;padding:24px;color:#222}
      table{width:100%;border-collapse:collapse;margin-bottom:12px}td,th{padding:5px 6px;border-bottom:1px solid #ddd;text-align:left}
      .text-right{text-align:right}.ss-net td{font-weight:bold;font-size:15px;border-top:2px solid #333}.text-muted{color:#777}
      h4{margin:0 0 4px}.slip-head{display:flex;justify-content:space-between;margin-bottom:14px}</style></head>
      <body>${el.innerHTML}</body></html>`);
    w.document.close();
    w.focus();
    setTimeout(() => { w.print(); }, 300);
  }

  // ───────────── helpers ─────────────
  private async afterSave(r: DbResult, modal?: string) {
    if (r.id > 0) {
      this.snack.showSuccess(r.message);
      if (modal) $(modal).modal('hide');
      await this.load();
      // the open staff window shows the new net (and releases with it)
      const d = this.detail;
      if (d && $('#ssDetailModal').hasClass('show')) await this.openDetail(this.sheet.find(x => x.ss_employee === d.ss_employee) || d);
    } else this.snack.showError(r.message);
  }

  private saveError(action: string, e: any) {
    this.log(action, e);
    this.snack.showError(e?.error?.message || 'Could not save');
  }

  private confirmDelete(title: string, text: string, go: () => void) {
    Swal.fire({ title, text, icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33' })
      .then(res => { if (res.isConfirmed) go(); });
  }

  payLabel(t: string) { return t === 'Daily' ? 'per day' : t === 'Hourly' ? 'per hour' : 'per month'; }
  fmt(v: any) { return this.money(v); }
  date(v: any): string { return v ? String(v).substring(0, 10) : ''; }
  monthName(v: any): string { return v ? format(new Date(String(v).substring(0, 7) + '-01T00:00:00'), 'MMM yyyy') : ''; }
  private esc(s: string) { return String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' } as any)[c]); }

  exportCsv() { this.sheetGrid?.api?.exportDataAsCsv({ fileName: `salary-${this.filter.month || 'month'}.csv` }); }

  private log(action: string, error: any) {
    if (error?.status !== 401) this.errorLog.createLog(this.pageLink, action, error?.message, this.currentUser.u_id);
  }
}
