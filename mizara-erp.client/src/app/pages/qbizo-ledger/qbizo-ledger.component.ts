import { Component, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

/** The shop opened on 15 Nov 2026: stock bought before this date is the opening stock. */
export const SHOP_OPENING = '2026-11-15';

/**
 * Offline ERP > Business Ledger (Qbizo report "ledger"): from the shop's opening date — opening stock at that date, then
 * purchases and sales since (Qbizo accounts), sales − purchases, expenses by account, what is left after expenses, cost
 * of goods sold and profit (opening stock + purchases − stock now), and the actual cash + bank balance now with what is
 * owed to suppliers. Month by month below. Plain tables only, so it opens fast. Same report as the staff app screen
 * (opened from Cash & Bank).
 */
@Component({
  selector: 'app-qbizo-ledger',
  templateUrl: './qbizo-ledger.component.html',
  styleUrls: ['./qbizo-ledger.component.css']
})
export class QbizoLedgerComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  from = SHOP_OPENING;
  to = '';
  s: any = null;          // summary row
  expenses: any[] = [];
  months: any[] = [];
  income: any[] = [];

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    const t = new Date();
    this.to = `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, '0')}-${String(t.getDate()).padStart(2, '0')}`;
    this.qbizo.onChange(() => this.init());
    await this.init();
  }
  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }
  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  async load() {
    if (!this.from || !this.to) return;
    this.loading = true;
    this.error = '';
    const r = await this.qbizo.report('ledger', { from: this.from, to: this.to });
    this.loading = false;
    if (!r.ok) { this.error = r.message || 'Could not load the ledger'; this.s = null; return; }
    const sets = r.sets || [];
    const x = sets[0]?.[0] || null;
    this.expenses = sets[1] || [];
    this.months = (sets[2] || []).map((m: any) => ({ ...m, diff: +m.sales - +m.purchases, left: +m.sales - +m.purchases - +m.expenses }));
    this.income = sets[3] || [];
    if (x) {
      const n = (k: string) => Number(x[k] || 0);
      const cogs = n('opening_stock') + n('purchases') - n('stock_now');
      this.s = {
        ...x,
        diff: n('sales') - n('purchases'),
        left: n('sales') - n('purchases') - n('expenses'),
        cogs,
        gross: n('sales') - cogs,
        net: n('sales') - cogs - n('expenses'),
        balance: n('cash_now') + n('bank_now'),
        holds: n('cash_now') + n('bank_now') + n('stock_now'),
        worth: n('cash_now') + n('bank_now') + n('stock_now') + n('receivable_now') - n('payable_now'),
      };
    } else this.s = null;
  }
  reset() { this.from = SHOP_OPENING; this.load(); }

  get expTotal() { return this.expenses.reduce((t, e) => t + Number(e.amount || 0), 0); }
  monthTotal(k: string) { return this.months.reduce((t, m) => t + Number(m[k] || 0), 0); }

  money(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : (n < 0 ? '−₹' : '₹') + Math.abs(n).toLocaleString('en-IN', { maximumFractionDigits: 0 }); }
  num(v: any): string { const n = Number(v); return v == null || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 0 }); }
  pct(a: number, b: number): string { return b ? (a * 100 / b).toFixed(1) + '%' : ''; }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  monthName(m: string): string { const x = new Date(m + '-01T00:00:00'); return isNaN(x.getTime()) ? m : x.toLocaleDateString('en-GB', { month: 'long', year: 'numeric' }); }
  print() { window.print(); }
}
