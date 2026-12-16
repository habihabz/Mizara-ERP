import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { Subscription } from 'rxjs';
import { ColDef, DomLayoutType } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format } from 'date-fns';
import Swal from 'sweetalert2';
import { BankAccount } from '../../models/bank-account.model';
import { Shop } from '../../models/shop.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { IuserService } from '../../services/iuser.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { IShopService } from '../../services/ishop.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ActionRendererComponent } from '../../directives/action.renderer';
declare var $: any;

@Component({
  selector: 'app-bank-accounts',
  templateUrl: './bank-accounts.component.html',
  styleUrls: ['./bank-accounts.component.css']
})
export class BankAccountsComponent implements OnInit, OnDestroy {
  pageLink: string = 'bank-accounts';
  domLayout: DomLayoutType = 'autoHeight';

  allRows: BankAccount[] = [];
  rows: BankAccount[] = [];
  account: BankAccount = new BankAccount();
  statusFilter: string = 'Y';
  shops: Shop[] = [];
  currentUser: User = new User();
  subscription: Subscription = new Subscription();

  currentTotal: number = 0;
  savingsTotal: number = 0;

  @ViewChild('bankGrid') bankGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private ibankAccountService: IBankAccountService,
    private ishopService: IShopService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Account", field: "ba_name", cellStyle: { fontWeight: 'bold' } },
    { headerName: "Bank", field: "ba_bank_name" },
    { headerName: "Account No", field: "ba_account_no" },
    { headerName: "IFSC", field: "ba_ifsc" },
    { headerName: "Branch", field: "ba_branch" },
    { headerName: "Type", field: "ba_type" },
    { headerName: "Shop", field: "ba_shop_name", valueFormatter: (p) => p.value || 'All shops' },
    { headerName: "Opening Balance", field: "ba_opening_balance", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    {
      headerName: "Ledger Balance", field: "ba_ledger_balance", valueFormatter: (p) => this.money(p.value),
      cellStyle: { textAlign: 'right', fontWeight: 'bold', color: '#28a745' }
    },
    { headerName: "Last Entered Balance", field: "ba_current_balance", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Entered On", field: "ba_balance_date", valueFormatter: (p) => p.value ? format(new Date(p.value), 'yyyy-MM-dd') : '-' },
    { headerName: "Savings Received", field: "ba_total_savings", valueFormatter: (p) => this.money(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: "Status", field: "ba_active_yn", valueFormatter: (p) => p.value === 'Y' ? 'Active' : 'Inactive' },
    { headerName: "Remarks", field: "ba_remarks" },
    {
      headerName: 'Ledger', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Ledger', action: 'onLedger', cssClass: 'btn btn-outline-secondary', icon: 'fa fa-book',
        onLedger: (data: any) => this.router.navigate(['/bank-ledger'], { queryParams: { account: data.ba_id } })
      }
    },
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

  ngOnInit(): void {
    this.loadAccounts();
    this.subscription.add(this.ibankAccountService.refresh$.subscribe(() => this.loadAccounts()));
    this.ishopService.getShops().subscribe(
      (data: Shop[]) => this.shops = data,
      (error: any) => this.log('getShops', error)
    );
  }

  ngOnDestroy(): void { this.subscription.unsubscribe(); }

  loadAccounts(): void {
    this.ibankAccountService.getBankAccounts(0).subscribe(
      (data: BankAccount[]) => {
        this.allRows = data;
        this.applyStatusFilter();
      },
      (error: any) => this.log('getBankAccounts', error)
    );
  }

  applyStatusFilter(): void {
    this.rows = this.statusFilter === 'All' ? this.allRows : this.allRows.filter(r => r.ba_active_yn === this.statusFilter);
    const active = this.allRows.filter(r => r.ba_active_yn === 'Y');
    this.currentTotal = active.filter(r => r.ba_type !== 'Savings').reduce((s, r) => s + (r.ba_ledger_balance || 0), 0);
    this.savingsTotal = active.filter(r => r.ba_type === 'Savings').reduce((s, r) => s + (r.ba_ledger_balance || 0), 0);
  }

  createBankAccount(): void {
    this.account = new BankAccount();
    this.setSelect2Values();
    $('#bankAccountFormModal').modal('show');
  }

  onEdit(data: BankAccount): void {
    this.ibankAccountService.getBankAccount(data.ba_id).subscribe(
      (b: BankAccount) => {
        this.account = b;
        this.setSelect2Values();
        $('#bankAccountFormModal').modal('show');
      },
      (error: any) => this.log('getBankAccount', error)
    );
  }

  onDelete(data: BankAccount): void {
    Swal.fire({
      title: 'Delete bank account?',
      text: data.ba_name,
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.ibankAccountService.deleteBankAccount(data.ba_id).subscribe(
        (result: DbResult) => {
          if (result.message === "Success") {
            this.snackBarService.showSuccess("Successfully Removed");
            this.ibankAccountService.refresh();
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('deleteBankAccount', error)
      );
    });
  }

  createOrUpdateBankAccount(): void {
    if (!this.account.ba_name?.trim()) {
      this.snackBarService.showError("Please enter the account name");
      return;
    }
    this.account.ba_cre_by = this.currentUser.u_id;
    const isUpdate = !!this.account.ba_id;
    this.ibankAccountService.createOrUpdateBankAccount(this.account).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {
          this.snackBarService.showSuccess(isUpdate ? "Successfully Updated" : "Successfully Created");
          this.ibankAccountService.refresh();
          $('#bankAccountFormModal').modal('hide');
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => this.log('createOrUpdateBankAccount', error)
    );
  }

  onShopChange(value: any) { this.account.ba_shop = +value || null; }

  setSelect2Values() {
    $("#ba_shop").val(this.account.ba_shop || 0).trigger('change');
  }

  onGridModelUpdated() {
    this.bankGrid?.api?.autoSizeAllColumns();
  }

  onExport() {
    this.bankGrid?.api?.exportDataAsCsv({ fileName: 'bank-accounts.csv' });
  }

  private money(value: any): string {
    return value != null ? Number(value).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : '';
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
