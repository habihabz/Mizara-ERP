import { Component, OnInit, ViewChild } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { ColDef, DomLayoutType, RowClassParams } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { endOfMonth, format, startOfMonth } from 'date-fns';
import { BankAccount, BankLedger } from '../../models/bank-account.model';
import { User } from '../../models/user.model';
import { DateRange } from '../../directives/date-range.directive';
import { IuserService } from '../../services/iuser.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { IErrorLogService } from '../../services/ierror.log.service';
declare var $: any;

@Component({
  selector: 'app-bank-ledger',
  templateUrl: './bank-ledger.component.html',
  styleUrls: ['./bank-ledger.component.css']
})
export class BankLedgerComponent implements OnInit {
  pageLink: string = 'bank-ledger';
  domLayout: DomLayoutType = 'autoHeight';

  accounts: BankAccount[] = [];
  account: BankAccount | null = null;
  from_date: string | null = null;
  to_date: string | null = null;
  showChecks = true;

  ledger: BankLedger[] = [];
  rows: BankLedger[] = [];
  pinnedBottomRowData: any[] = [];
  opening = 0;
  closing = 0;
  totalCredit = 0;
  totalDebit = 0;
  lastCheck: BankLedger | null = null;
  currentUser: User = new User();

  @ViewChild('ledgerGrid') ledgerGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private route: ActivatedRoute,
    private ibankAccountService: IBankAccountService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Date", field: "bl_date", valueFormatter: (p) => p.node?.rowPinned ? 'Total' : this.fmtDate(p.value) },
    {
      headerName: "Type", field: "bl_type",
      cellStyle: (p) => p.node.rowPinned ? null : { color: this.typeColor(p.data), fontWeight: 'bold' }
    },
    { headerName: "Description", field: "bl_description" },
    { headerName: "Shop", field: "bl_shop" },
    { headerName: "Reference", field: "bl_reference" },
    {
      headerName: "Money Out", field: "bl_debit", valueFormatter: (p) => this.money(p.value),
      cellStyle: (p) => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : '#c82333' })
    },
    {
      headerName: "Money In", field: "bl_credit", valueFormatter: (p) => this.money(p.value),
      cellStyle: (p) => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : '#1e7e34' })
    },
    {
      headerName: "Balance", field: "bl_balance", valueFormatter: (p) => this.money(p.value),
      cellStyle: { textAlign: 'right', fontWeight: 'bold' }
    },
    {
      headerName: "Entered Balance", field: "bl_entered_balance", valueFormatter: (p) => this.money(p.value),
      cellStyle: { textAlign: 'right' }
    },
    {
      headerName: "Difference", field: "bl_difference", valueFormatter: (p) => this.money(p.value),
      cellStyle: (p): any => {
        if (p.node.rowPinned || p.value == null) return { textAlign: 'right' };
        return { textAlign: 'right', fontWeight: 'bold', color: p.value < 0 ? '#dc3545' : p.value > 0 ? '#fd7e14' : '#28a745' };
      }
    },
  ];

  defaultColDef = { sortable: false, filter: true };

  getRowStyle = (p: RowClassParams): any => {
    if (p.node.rowPinned) return { background: '#669999', color: '#fff', fontWeight: 'bold' };
    if (p.data?.bl_type === 'Opening') return { background: '#eef3f6', fontWeight: 'bold' };
    if (p.data?.bl_type === 'Balance check') return { background: '#fafbfc', fontStyle: 'italic', color: '#73879C' };
    return undefined;
  };

  ngOnInit(): void {
    const now = new Date();
    this.from_date = format(startOfMonth(now), 'yyyy-MM-dd');
    this.to_date = format(endOfMonth(now), 'yyyy-MM-dd');

    this.ibankAccountService.getBankAccounts(0).subscribe(
      (data: BankAccount[]) => {
        this.accounts = data;
        const requested = +(this.route.snapshot.queryParamMap.get('account') || 0);
        const pick = data.find(b => b.ba_id === requested) || data.find(b => b.ba_active_yn === 'Y') || data[0];
        if (pick) {
          this.account = pick;
          setTimeout(() => $('#lAccount').val(pick.ba_id).trigger('change'));
          this.loadLedger();
        }
      },
      (error: any) => this.log('getBankAccounts', error)
    );
  }

  onAccountChange(value: any): void {
    const id = +value || 0;
    if (!id || id === this.account?.ba_id) return;
    this.account = this.accounts.find(b => b.ba_id === id) || null;
    this.loadLedger();
  }

  onRangeChange(range: DateRange): void {
    this.from_date = range.from;
    this.to_date = range.to;
    this.loadLedger();
  }

  loadLedger(): void {
    if (!this.account) return;
    this.ibankAccountService.getBankLedger(this.account.ba_id, this.from_date, this.to_date).subscribe(
      (data: BankLedger[]) => {
        this.ledger = data;
        this.opening = data.find(r => r.bl_type === 'Opening')?.bl_balance || 0;
        this.closing = data.length ? data[data.length - 1].bl_balance : this.opening;
        this.totalCredit = data.reduce((s, r) => s + (r.bl_credit || 0), 0);
        this.totalDebit = data.reduce((s, r) => s + (r.bl_debit || 0), 0);
        const checks = data.filter(r => r.bl_type === 'Balance check');
        this.lastCheck = checks.length ? checks[checks.length - 1] : null;
        this.pinnedBottomRowData = [{ bl_debit: this.totalDebit, bl_credit: this.totalCredit, bl_balance: this.closing }];
        this.applyRows();
      },
      (error: any) => this.log('getBankLedger', error)
    );
  }

  applyRows(): void {
    // Latest on top, opening balance last (the server sends oldest first, as the totals need it).
    this.rows = this.ledger.filter(r => this.showChecks || r.bl_type !== 'Balance check').reverse();
  }

  diffClass(v: number | null): string {
    if (v == null) return '';
    return v < 0 ? 'diff-short' : v > 0 ? 'diff-excess' : 'diff-ok';
  }

  goToBankAccounts(): void { this.router.navigate(['/bank-accounts']); }

  onGridModelUpdated(): void { this.ledgerGrid?.api?.autoSizeAllColumns(); }

  onExport(): void {
    const name = (this.account?.ba_name || 'bank').replace(/[^a-z0-9]+/gi, '-').toLowerCase();
    this.ledgerGrid?.api?.exportDataAsCsv({ fileName: `ledger-${name}-${this.from_date}-to-${this.to_date}.csv` });
  }

  fmtDate(value: any): string {
    return value ? format(new Date(value), 'dd MMM yyyy') : '';
  }

  private typeColor(d: BankLedger): string {
    switch (d?.bl_type) {
      case 'Collection': case 'Cash deposit': case 'Savings in': case 'Purchase return': return '#1e7e34';
      case 'Expense': case 'Savings out': case 'Purchase money': return '#c82333';
      case 'Balance check': return '#73879C';
      default: return '#2A3F54';
    }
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
