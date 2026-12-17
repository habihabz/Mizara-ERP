import { Component, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { IBankAccountService } from '../../services/ibank-account.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

/**
 * Offline ERP > Cash & Bank: money in the cash box and the bank as the till (Qbizo) books it — cash and UPI / card
 * sales, returns and the expenses entered in Qbizo (report "cashBank": 1 books, 2 last 14 days, 3 latest entries) —
 * plus the ERP bank accounts (ledger balance and last counted balance). Same report as the mobile Cash & Bank screen.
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

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService, private banks: IBankAccountService) {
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
    const erp = firstValueFrom(this.banks.getBankAccounts(0)).catch(() => [] as any[]);
    if (this.ready) {
      const r = await this.qbizo.report('cashBank', {});
      if (r.ok) {
        this.books = r.sets?.[0] ?? [];
        this.days = r.sets?.[1] ?? [];
        this.entries = r.sets?.[2] ?? [];
        this.loadedAt = new Date();
      } else this.error = r.message || 'Could not read the till';
    }
    this.erpBanks = ((await erp) as any[] || []).filter(a => a.ba_active_yn !== 'N');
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
}
