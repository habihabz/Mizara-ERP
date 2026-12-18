import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { Subscription } from 'rxjs';
import { ColDef, DomLayoutType, RowClassParams } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { endOfMonth, format, startOfMonth } from 'date-fns';
import Swal from 'sweetalert2';
import { Expense, ExpenseFilter } from '../../models/expense.model';
import { BankAccount } from '../../models/bank-account.model';
import { MasterData } from '../../models/master.data.model';
import { RequestParms } from '../../models/requestParms';
import { Shop } from '../../models/shop.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { DateRange } from '../../directives/date-range.directive';
import { IuserService } from '../../services/iuser.service';
import { IExpenseService } from '../../services/iexpense.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { IMasterDataService } from '../../services/imaster.data.service';
import { IShopService } from '../../services/ishop.service';
import { ShopContextService } from '../../services/shop-context.service';
import { IMoneyBookService } from '../../services/imoney-book.service';
import { MoneyPot } from '../../models/money-book.model';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ActionRendererComponent } from '../../directives/action.renderer';
declare var $: any;

@Component({
  selector: 'app-expenses',
  templateUrl: './expenses.component.html',
  styleUrls: ['./expenses.component.css']
})
export class ExpensesComponent implements OnInit, OnDestroy {
  pageLink: string = 'expenses';
  domLayout: DomLayoutType = 'autoHeight';

  rows: Expense[] = [];
  filter: ExpenseFilter = new ExpenseFilter();
  expense: Expense = new Expense();

  shops: Shop[] = [];
  categories: MasterData[] = [];
  accounts: BankAccount[] = [];
  pots: MoneyPot[] = [];   // money book pots of the shop: where a cash expense was paid from
  currentUser: User = new User();
  subscription: Subscription = new Subscription();

  total = 0;
  cashTotal = 0;
  bankTotal = 0;
  purchaseTotal = 0;   // travel / food … paid out of purchase money
  byCategory: { name: string; amount: number; pct: number }[] = [];
  pinnedBottomRowData: any[] = [];

  @ViewChild('expenseGrid') expenseGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private iexpenseService: IExpenseService,
    private ibankAccountService: IBankAccountService,
    private imasterDataService: IMasterDataService,
    private ishopService: IShopService,
    private imoneyBook: IMoneyBookService,
    public shopContext: ShopContextService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Date", field: "ex_date", valueFormatter: (p) => p.node?.rowPinned ? 'Total' : this.fmtDate(p.value) },
    { headerName: "Category", field: "ex_category_name" },
    { headerName: "Description", field: "ex_description", cellStyle: { fontWeight: 'bold' } },
    { headerName: "Paid To", field: "ex_paid_to" },
    {
      headerName: "Paid By", field: "ex_payment_mode",
      valueFormatter: (p) => p.value === 'Purchase' ? 'Purchase money' : (p.value || ''),
      cellStyle: (p) => p.node.rowPinned ? null : {
        color: p.value === 'Bank' ? '#3a87ad' : p.value === 'Purchase' ? '#6f42c1' : '#a07c12', fontWeight: 'bold'
      }
    },
    {
      headerName: "Account", field: "ex_account_name",
      valueGetter: (p) => p.data?.ex_purchase_advance ? `Purchase Money #${p.data.ex_purchase_advance}`
        : p.data?.ex_pot ? (this.pots.find(x => x.mp_id === p.data.ex_pot)?.mp_name || 'Other pot') : p.data?.ex_account_name
    },
    { headerName: "Reference", field: "ex_reference" },
    {
      headerName: "Amount", field: "ex_amount", valueFormatter: (p) => this.money(p.value),
      cellStyle: (p) => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : '#c82333' })
    },
    { headerName: "Remarks", field: "ex_remarks" },
    { headerName: "Recorded By", field: "ex_cre_by_name" },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit',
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

  getRowStyle = (p: RowClassParams): any =>
    p.node.rowPinned ? { background: '#669999', color: '#fff', fontWeight: 'bold' } : undefined;

  ngOnInit(): void {
    const now = new Date();
    this.filter.from_date = format(startOfMonth(now), 'yyyy-MM-dd');
    this.filter.to_date = format(endOfMonth(now), 'yyyy-MM-dd');
    // Global shop (chosen at login / switched by an admin): reload whenever it changes
    this.subscription.add(this.shopContext.shopId$.subscribe(id => { this.filter.shop = id; this.loadExpenses(); this.loadPots(); }));
    this.subscription.add(this.iexpenseService.refresh$.subscribe(() => this.loadExpenses()));

    this.ishopService.getShops().subscribe(
      (data: Shop[]) => this.shops = data.filter(s => s.s_active_yn === 'Y'),
      (error: any) => this.log('getShops', error)
    );
    const parms = new RequestParms();
    parms.type = 'Expense Category';
    this.imasterDataService.getMasterDatasByType(parms).subscribe(
      (data: MasterData[]) => this.categories = data.filter(c => c.md_active_yn !== 'N'),
      (error: any) => this.log('getMasterDatasByType', error)
    );
    this.loadAccounts();
  }

  ngOnDestroy(): void { this.subscription.unsubscribe(); }

  private loadPots(): void {
    if (!this.shopContext.shopId) return;
    this.imoneyBook.getMoneyPots(this.shopContext.shopId).subscribe(
      (data: MoneyPot[]) => this.pots = data,
      (error: any) => this.log('getMoneyPots', error)
    );
  }

  /** Pots a cash expense can be paid from: cash box (0), change, petty cash, savings box, owner. */
  get cashPots(): MoneyPot[] {
    return this.pots.filter(p => p.mp_type !== 'Bank' && p.mp_type !== 'Cash' && (p.mp_shop === this.expense.ex_shop || p.mp_id === this.expense.ex_pot));
  }

  private loadAccounts(): void {
    this.ibankAccountService.getBankAccounts(0).subscribe(
      (data: BankAccount[]) => this.accounts = data,
      (error: any) => this.log('getBankAccounts', error)
    );
  }

  loadExpenses(): void {
    this.iexpenseService.getExpenses(this.filter).subscribe(
      (data: Expense[]) => {
        this.rows = data;
        this.total = data.reduce((s, r) => s + (r.ex_amount || 0), 0);
        this.cashTotal = data.filter(r => r.ex_payment_mode === 'Cash').reduce((s, r) => s + (r.ex_amount || 0), 0);
        this.bankTotal = data.filter(r => r.ex_payment_mode === 'Bank').reduce((s, r) => s + (r.ex_amount || 0), 0);
        this.purchaseTotal = this.total - this.cashTotal - this.bankTotal;

        const map = new Map<string, number>();
        data.forEach(r => map.set(r.ex_category_name || 'Uncategorised', (map.get(r.ex_category_name || 'Uncategorised') || 0) + (r.ex_amount || 0)));
        const sorted = [...map.entries()].sort((a, b) => b[1] - a[1]).slice(0, 4);
        const max = sorted.length ? sorted[0][1] : 1;
        this.byCategory = sorted.map(([name, amount]) => ({ name, amount, pct: (amount / max) * 100 }));

        this.pinnedBottomRowData = data.length ? [{ ex_amount: this.total }] : [];
      },
      (error: any) => this.log('getExpenses', error)
    );
  }

  onRangeChange(range: DateRange): void {
    this.filter.from_date = range.from;
    this.filter.to_date = range.to;
    this.loadExpenses();
  }

  onFilterCategory(value: any): void { this.filter.category = +value || 0; this.loadExpenses(); }

  // ─── Form ────────────────────────────────────────────────
  get shopAccounts(): BankAccount[] {
    return this.accounts.filter(b => b.ba_active_yn === 'Y' && (!b.ba_shop || b.ba_shop === this.expense.ex_shop)
      || b.ba_id === this.expense.ex_account);
  }

  createExpense(keep?: Expense): void {
    const e = new Expense();
    e.ex_date = keep?.ex_date || format(new Date(), 'yyyy-MM-dd');
    e.ex_shop = this.shopContext.shopId;
    e.ex_payment_mode = keep?.ex_payment_mode || 'Cash';
    e.ex_account = keep?.ex_account || null;
    e.ex_pot = keep?.ex_pot || null;
    this.expense = e;
    this.setSelect2Values();
    $('#expenseModal').modal('show');
    setTimeout(() => $('#ex_amount').focus(), 400);
  }

  /** Travel / food paid out of purchase money is managed on the Purchase Money page. */
  private purchaseLinked(row: Expense): boolean {
    if (!row.ex_purchase_advance) return false;
    Swal.fire({
      title: 'Paid from purchase money',
      html: `This expense belongs to <b>Purchase Money #${row.ex_purchase_advance}</b>.<br>Edit or remove it there.`,
      icon: 'info',
      showCancelButton: true,
      confirmButtonText: 'Open Purchase Money'
    }).then(res => { if (res.isConfirmed) this.router.navigate(['/purchase-money']); });
    return true;
  }

  onEdit(row: Expense): void {
    if (this.purchaseLinked(row)) return;
    this.iexpenseService.getExpense(row.ex_id).subscribe(
      (e: Expense) => {
        e.ex_date = e.ex_date ? String(e.ex_date).substring(0, 10) : null;
        this.expense = e;
        this.setSelect2Values();
        $('#expenseModal').modal('show');
      },
      (error: any) => this.log('getExpense', error)
    );
  }

  setMode(mode: string): void {
    this.expense.ex_payment_mode = mode;
    if (mode === 'Bank' && !this.expense.ex_account && this.shopAccounts.length > 0) {
      const def = this.shops.find(s => s.s_id === this.expense.ex_shop)?.s_bank_account;   // the shop's default bank account
      this.expense.ex_account = this.shopAccounts.find(b => b.ba_id === def)?.ba_id || (this.shopAccounts.find(b => b.ba_type === 'Current') || this.shopAccounts[0]).ba_id;
    }
  }

  onShopChange(value: any): void {
    this.expense.ex_shop = +value || 0;
    if (this.expense.ex_account && !this.shopAccounts.some(b => b.ba_id === this.expense.ex_account)) {
      this.expense.ex_account = null;
    }
  }

  onCategoryChange(value: any): void { this.expense.ex_category = +value || null; }

  setSelect2Values(): void {
    $('#ex_category').val(this.expense.ex_category || 0).trigger('change');
  }

  save(addAnother: boolean): void {
    const e = this.expense;
    if (!e.ex_date) { this.snackBarService.showError('Please enter the date'); return; }
    if (!e.ex_shop) { this.snackBarService.showError('Please select a shop'); return; }
    if (!e.ex_category) { this.snackBarService.showError('Please select a category'); return; }
    if (!e.ex_description?.trim()) { this.snackBarService.showError('Please enter a description'); return; }
    if (!e.ex_amount || e.ex_amount <= 0) { this.snackBarService.showError('Amount must be greater than zero'); return; }
    if (e.ex_payment_mode === 'Bank' && !e.ex_account) { this.snackBarService.showError('Select the bank account it was paid from'); return; }

    const isUpdate = !!e.ex_id;
    this.iexpenseService.createOrUpdateExpense(e, this.currentUser.u_id).subscribe(
      (result: DbResult) => {
        if (result.message === 'Success') {
          this.snackBarService.showSuccess(isUpdate ? 'Expense updated' : 'Expense saved');
          this.iexpenseService.refresh();
          this.loadAccounts();
          if (addAnother) {
            this.createExpense(e);
          } else {
            $('#expenseModal').modal('hide');
          }
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => this.log('createOrUpdateExpense', error)
    );
  }

  onDelete(row: Expense): void {
    if (this.purchaseLinked(row)) return;
    Swal.fire({
      title: 'Delete expense?',
      html: `${row.ex_description}<br><b>₹ ${this.money(row.ex_amount)}</b> — ${this.fmtDate(row.ex_date)}`,
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.iexpenseService.deleteExpense(row.ex_id).subscribe(
        (result: DbResult) => {
          if (result.message === 'Success') {
            this.snackBarService.showSuccess('Successfully Removed');
            this.iexpenseService.refresh();
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('deleteExpense', error)
      );
    });
  }

  // ─── Grid helpers ────────────────────────────────────────
  onGridModelUpdated(): void { this.expenseGrid?.api?.autoSizeAllColumns(); }

  onExport(): void { this.expenseGrid?.api?.exportDataAsCsv({ fileName: 'expenses.csv' }); }

  private money(value: any): string {
    return value != null ? Number(value).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : '';
  }

  private fmtDate(value: any): string {
    return value ? format(new Date(value), 'dd MMM yyyy') : '';
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
