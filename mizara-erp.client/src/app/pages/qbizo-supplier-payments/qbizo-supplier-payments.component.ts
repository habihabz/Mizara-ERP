import { Component, OnInit } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { environment } from '../../../environments/environment';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

/** Qbizo purchases start in Oct 2026: the default period starts here so every bill is in it. */
export const SUPPLIER_FROM = '2026-10-01';

/** Lower-case letters and digits only, so "A ONE FANCY, TIRUR" and "A One Fancy Tirur" match. */
export function supplierKey(name: string): string { return String(name || '').toLowerCase().replace(/[^a-z0-9]/g, ''); }

/** Letters to change to turn a into b (edit distance), stopping early above max. */
export function editDistance(a: string, b: string, max = 3): number {
  if (Math.abs(a.length - b.length) > max) return max + 1;
  let prev = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    const cur = [i];
    for (let j = 1; j <= b.length; j++) cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    if (Math.min(...cur) > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

/**
 * Offline ERP > Supplier Payments. Qbizo report "supplierPayments" (each supplier account under Accounts Payable: opening,
 * billed, returned, paid, other, balance) merged by supplier name with the ERP purchase-money bills
 * (SupplierPayment/getAdvancePayments):
 * An ERP bill goes to the Qbizo supplier with the same name, else to the supplier with a Qbizo bill of the same amount
 * (±₹1) within 7 days, else to the one supplier whose name starts with the other or is spelt at most 2 letters differently (names typed differently in each).
 *  - a Qbizo supplier: the ERP paid amount is taken off the Qbizo balance (the bill itself is in Qbizo);
 *  - a supplier only in the ERP: billed = ERP bill amount, paid = ERP paid, balance = the difference;
 *  - purchase money marked posted (keyed into Qbizo) is listed but not counted again.
 * A supplier row opens the statement (Qbizo "supplierStatement" + that supplier's ERP payments, running balance).
 * Same report as the staff app screen (Purchase Dashboard / Cash & Bank).
 */
@Component({
  selector: 'app-qbizo-supplier-payments',
  templateUrl: './qbizo-supplier-payments.component.html',
  styleUrls: ['../qbizo-ledger/qbizo-ledger.component.css', './qbizo-supplier-payments.component.css']
})
export class QbizoSupplierPaymentsComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';
  erpError = '';

  from = SUPPLIER_FROM;
  to = '';
  search = '';
  owedOnly = false;

  all: any[] = [];        // merged supplier rows
  rows: any[] = [];       // filtered
  payments: any[] = [];   // Qbizo + ERP payments, newest first
  tot: any = null;

  sel: any = null;        // statement
  stLoading = false;
  stError = '';
  stLines: any[] = [];
  st: any = null;

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService, private http: HttpClient) {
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

  private async erpPayments(): Promise<any[]> {
    this.erpError = '';
    try {
      return await firstValueFrom(this.http.post<any[]>(`${environment.serverHostAddress}/api/SupplierPayment/getAdvancePayments`,
        { shop: 0, status: '', from_date: this.from, to_date: this.to })) || [];
    } catch {
      this.erpError = 'Purchase money payments from the ERP could not be loaded: showing Qbizo only.';
      return [];
    }
  }

  async load() {
    if (!this.from || !this.to) return;
    this.loading = true;
    this.error = '';
    const [r, erp] = await Promise.all([this.qbizo.report('supplierPayments', { from: this.from, to: this.to }), this.erpPayments()]);
    this.loading = false;
    if (!r.ok) { this.error = r.message || 'Could not load supplier payments'; this.all = []; this.rows = []; this.payments = []; this.tot = null; return; }
    const sets = r.sets || [];
    const byKey = new Map<string, any>();
    this.all = (sets[0] || []).map((s: any) => {
      const row = { ...s, opening: +s.opening || 0, billed: +s.billed || 0, returned: +s.returned || 0, paid: +s.paid || 0, other: +s.other || 0,
                    qbizo_balance: +s.balance || 0, erp_paid: 0, erp_posted: 0, erp_bills: 0, inQbizo: true };
      byKey.set(supplierKey(s.supplier), row);
      return row;
    });
    const pays: any[] = (sets[1] || []).map((p: any) => ({ date: p.date, supplier: p.supplier, supplier_id: p.supplier_id, source: 'Qbizo',
      ref: `${p.voucher || ''} ${p.voucher_no || ''}`.trim(), note: p.narration || '', amount: +p.amount || 0, counted: true }));
    const qBills: any[] = (sets[2] || []).map((q: any) => ({ id: q.supplier_id, t: Date.parse(String(q.date).slice(0, 10)), amount: +q.amount || 0, used: false }));
    const qRows = [...this.all];
    for (const b of erp) {
      const name = String(b.supplier || '').trim() || 'Supplier not named';
      const key = supplierKey(name);
      let row = byKey.get(key);
      let how = '';
      if (!row && +b.bill_amount > 0) {
        const t = Date.parse(String(b.date).slice(0, 10));
        const hits = qBills.filter(q => !q.used && Math.abs(q.amount - +b.bill_amount) < 1 && Math.abs(q.t - t) <= 7 * 86400000);
        const ids = [...new Set(hits.map(q => q.id))];
        if (ids.length === 1) {
          row = qRows.find(x => x.supplier_id === ids[0]);
          hits.sort((a, c) => Math.abs(a.t - t) - Math.abs(c.t - t))[0].used = true;
          if (row) how = 'matched by bill amount';
        }
      }
      if (!row && key.length >= 5) {
        const like = qRows.filter(x => { const k = supplierKey(x.supplier); return k.startsWith(key) || key.startsWith(k); });
        if (like.length === 1) { row = like[0]; how = 'matched by name'; }
      }
      if (!row && key.length >= 6) {
        const near = qRows.filter(x => editDistance(key, supplierKey(x.supplier), 2) <= 2);
        if (near.length === 1) { row = near[0]; how = 'matched by name'; }
      }
      if (row && how) byKey.set(key, row);
      if (!row) {
        row = { supplier_id: 0, supplier: name, opening: 0, billed: 0, returned: 0, paid: 0, other: 0, qbizo_balance: 0, bills: 0,
                last_bill: null, last_paid: null, erp_paid: 0, erp_posted: 0, erp_bills: 0, inQbizo: false };
        byKey.set(key, row);
        this.all.push(row);
      }
      const posted = b.posted_yn === 'Y';
      const paid = +b.paid_amount || 0;
      row.erp_bills++;
      if (posted) row.erp_posted += paid;
      else {
        row.erp_paid += paid;
        if (!row.inQbizo) { row.billed += +b.bill_amount || 0; row.bills++; if (!row.last_bill || b.date > row.last_bill) row.last_bill = b.date; }
      }
      if (paid > 0 && (!row.last_paid || b.date > row.last_paid)) row.last_paid = b.date;
      pays.push({ date: b.date, supplier: row.supplier, supplier_id: row.supplier_id, source: 'Purchase money',
        ref: `Bill ${b.bill_no || '-'} · #${b.advance_id}`,
        note: [how ? `"${name}" ${how}` : '', b.person, posted ? 'posted in Qbizo, not counted again' : ''].filter(x => x).join(' · '),
        amount: paid, bill_amount: +b.bill_amount || 0, counted: !posted });
    }
    for (const row of this.all) row.balance = row.inQbizo ? row.qbizo_balance - row.erp_paid : row.billed - row.erp_paid;
    this.all.sort((a, b) => b.balance - a.balance || String(a.supplier).localeCompare(String(b.supplier)));
    this.payments = pays.sort((a, b) => String(b.date).localeCompare(String(a.date)));
    this.filter();
    if (this.sel) this.open(this.all.find(x => supplierKey(x.supplier) === supplierKey(this.sel.supplier)) || null);
  }

  filter() {
    const q = supplierKey(this.search);
    this.rows = this.all.filter(r => (!q || supplierKey(r.supplier).includes(q)) && (!this.owedOnly || Math.abs(r.balance) >= 1));
    const sum = (k: string) => this.rows.reduce((t, r) => t + (+r[k] || 0), 0);
    this.tot = { opening: sum('opening'), billed: sum('billed'), returned: sum('returned'), paid: sum('paid'), erp_paid: sum('erp_paid'),
                 other: sum('other'), balance: sum('balance'), bills: sum('bills'), owing: this.rows.filter(r => r.balance >= 1).length };
  }
  reset() { this.from = SUPPLIER_FROM; this.load(); }

  async open(row: any) {
    this.sel = row;
    this.stLines = []; this.st = null; this.stError = '';
    if (!row) return;
    const erp = this.payments.filter(p => p.source === 'Purchase money' && supplierKey(p.supplier) === supplierKey(row.supplier));
    const erpLines = erp.map(p => ({ date: p.date, voucher: 'Purchase money', voucher_no: p.ref, debit: p.counted ? p.amount : 0, credit: 0,
                                     narration: p.note, erp: true, muted: !p.counted }));
    let opening = 0, lines: any[] = [];
    if (row.inQbizo && row.supplier_id) {
      this.stLoading = true;
      const r = await this.qbizo.report('supplierStatement', { id: row.supplier_id, from: this.from, to: this.to });
      this.stLoading = false;
      if (this.sel !== row) return;
      if (!r.ok) { this.stError = r.message || 'Could not load the statement'; return; }
      const h = r.sets?.[0]?.[0] || {};
      opening = +h.opening || 0;
      this.st = h;
      lines = (r.sets?.[1] || []).map((l: any) => ({ ...l, debit: +l.debit || 0, credit: +l.credit || 0 }));
    } else {
      lines = erp.filter(p => p.counted).map(p => ({ date: p.date, voucher: 'Purchase money bill', voucher_no: p.ref, debit: 0,
        credit: p.bill_amount, narration: 'Bill paid from purchase money (not in Qbizo)' }));
    }
    let bal = opening;
    this.stLines = [...lines, ...erpLines].sort((a, b) => String(a.date).localeCompare(String(b.date)) || (a.erp ? 1 : 0) - (b.erp ? 1 : 0))
      .map(l => { bal += l.credit - l.debit; return { ...l, balance: bal }; });
    this.st = { ...(this.st || {}), supplier: row.supplier, opening, closing: bal };
  }
  close() { this.sel = null; }

  money(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : (n < 0 ? '−₹' : '₹') + Math.abs(n).toLocaleString('en-IN', { maximumFractionDigits: 0 }); }
  day(d: string): string { if (!d) return ''; const x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  print() { window.print(); }
}
