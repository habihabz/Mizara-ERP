import { Component, DoCheck, Input } from '@angular/core';
import { BankAccount } from '../models/bank-account.model';
import { DENOMINATIONS } from '../models/daily-cash.model';
import { Employee } from '../models/employee.model';
import { CASH_POT_TYPES, MoneyPot, NoteCount } from '../models/money-book.model';
import { SalaryAdvance } from '../models/staff-salary.model';
import { IMoneyBookService } from '../services/imoney-book.service';

/** What is missing in the payment part of an advance (null = fine). */
export function advancePayProblem(a: SalaryAdvance): string | null {
  if (a.sa_payment_mode === 'Bank' ? !a.sa_account : !a.sa_pot) return 'Please choose where the advance is paid from';
  if (!(+(a.sa_amount || 0) > 0)) return 'Please enter the notes or the amount paid';
  return null;
}

/**
 * Salary advance: "Paid from" (money book pot of the staff member's shop, owner's money or a bank account) and the amount.
 * Cash pots are paid by counting notes; their total is the amount. Writes sa_payment_mode, sa_account, sa_pot, sa_denoms, sa_amount.
 */
@Component({
  selector: 'app-advance-pay',
  template: `
    <p class="text-muted" *ngIf="!advance.sa_employee">Choose the staff member to enter the payment.</p>
    <ng-container *ngIf="advance.sa_employee">
      <div class="form-group"><label>Paid from (money book) <span class="text-danger">*</span></label>
        <select class="form-control" [(ngModel)]="from" (ngModelChange)="apply()" aria-label="Paid from">
          <option value="">Select</option>
          <optgroup label="Cash"><option *ngFor="let p of pots" [value]="'P' + p.mp_id">{{ potLabel(p) }}</option></optgroup>
          <optgroup label="Bank"><option *ngFor="let b of banks" [value]="'B' + b.ba_id">{{ b.ba_name }}</option></optgroup>
        </select>
        <small class="text-danger" *ngIf="failed">Could not load the money book pots. <a href="javascript:void(0)" (click)="load()">Try again</a></small>
      </div>
      <div class="ap-notes" *ngIf="byNotes">
        <div class="ap-note" *ngFor="let n of rows">
          <label>₹{{ n.d }}<span *ngIf="n.t === 'C'"> coin</span></label>
          <input type="number" min="0" step="1" class="form-control form-control-sm" [(ngModel)]="n.c" (ngModelChange)="apply()"
            [class.is-invalid]="tooMany(n)" [attr.aria-label]="n.d + (n.t === 'C' ? ' coin' : ' note') + ' count'">
          <small [class.text-danger]="tooMany(n)" *ngIf="haveOf(n) !== null">have {{ haveOf(n) }}</small>
        </div>
      </div>
      <p *ngIf="byNotes">Advance <b>₹{{ advance.sa_amount || 0 | number:'1.2-2' }}</b>
        <small class="text-muted" *ngIf="oldAmount && !total"> — entered before notes were counted</small></p>
      <div class="form-group" *ngIf="from && !byNotes"><label>Amount <span class="text-danger">*</span></label>
        <input type="number" class="form-control" min="0" step="0.01" [(ngModel)]="advance.sa_amount" aria-label="Amount"></div>
    </ng-container>`,
  styles: [`
    .ap-notes { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 10px; }
    .ap-note { width: 72px; }
    .ap-note label { font-size: 12px; font-weight: 600; margin-bottom: 2px; }
    .ap-note small { color: #73879c; }
  `]
})
export class AdvancePayComponent implements DoCheck {
  @Input() advance: SalaryAdvance = new SalaryAdvance();
  @Input() employees: Employee[] = [];
  @Input() banks: BankAccount[] = [];

  /** 'P<pot id>' or 'B<bank account id>' */
  from = '';
  pots: MoneyPot[] = [];
  rows: NoteCount[] = [];
  failed = false;
  /** Amount of an entry saved without notes: stays when no notes are entered. */
  oldAmount: number | null = null;

  private potNotes: { mp_id: number; t: string; d: number; c: number }[] = [];
  private savedPot: number | null = null;
  private savedRows: NoteCount[] = [];
  private seen?: SalaryAdvance;
  private seenShop = -1;

  constructor(private moneyBook: IMoneyBookService) { }

  /** The parent replaces the advance when a form opens and changes sa_employee in place. */
  ngDoCheck(): void {
    const a = this.advance;
    const opened = a !== this.seen;
    if (opened) {
      this.seen = a;
      this.rows = this.parse(a.sa_denoms);
      this.savedPot = a.sa_id ? a.sa_pot : null;
      this.savedRows = this.parse(a.sa_id ? a.sa_denoms : null);
      this.oldAmount = a.sa_id && a.sa_payment_mode === 'Cash' && !a.sa_denoms ? a.sa_amount : null;
      this.from = a.sa_payment_mode === 'Bank' ? (a.sa_account ? 'B' + a.sa_account : '') : (a.sa_pot ? 'P' + a.sa_pot : '');
    }
    if (a.sa_employee && (opened || this.shop !== this.seenShop)) this.load();
  }

  private get shop(): number { return this.employees.find(e => e.e_id === this.advance.sa_employee)?.e_shop || 0; }

  load(): void {
    const shop = this.seenShop = this.shop, a = this.advance;
    const still = () => this.advance === a && this.seenShop === shop;
    this.failed = false;
    this.pots = [];
    this.potNotes = [];
    this.moneyBook.getMoneyPots(shop).subscribe(d => {
      if (!still()) return;
      this.pots = d.filter(p => p.mp_type !== 'Bank');
      if (!this.from.startsWith('B') && !this.pot) {
        const box = shop ? this.pots.find(p => p.mp_type === 'Cash') : undefined;
        this.from = box ? 'P' + box.mp_id : '';
      }
      this.apply();
    }, () => { if (still()) this.failed = true; });
    this.moneyBook.getMoneyNotes(shop).subscribe(d => {
      if (still()) this.potNotes = (d?.rows || []).map((x: any) => ({ mp_id: +x.mp_id, t: x.t, d: +x.d, c: +x.c }));
    }, () => { });   // "have" is only a help
  }

  get pot(): MoneyPot | undefined { return this.pots.find(p => 'P' + p.mp_id === this.from); }
  get byNotes(): boolean { return !!this.pot && CASH_POT_TYPES.includes(this.pot.mp_type); }
  get total(): number { return this.rows.reduce((s, r) => s + this.count(r) * r.d, 0); }

  apply(): void {
    const a = this.advance, bank = this.from.startsWith('B');
    a.sa_payment_mode = bank ? 'Bank' : 'Cash';
    a.sa_account = bank ? +this.from.substring(1) : null;
    a.sa_pot = this.pot?.mp_id ?? null;
    const notes = this.byNotes ? this.rows.filter(r => this.count(r) > 0).map(r => ({ t: r.t, d: r.d, c: this.count(r) })) : [];
    a.sa_denoms = notes.length ? JSON.stringify(notes) : null;
    if (this.byNotes) a.sa_amount = notes.length ? this.total : this.oldAmount;
  }

  /** Notes the pot holds now; an entry being edited has already taken its own, so they count as still there. */
  haveOf(r: NoteCount): number | null {
    const own = this.potNotes.filter(n => n.mp_id === this.pot?.mp_id);
    if (!own.length) return null;
    const back = this.savedPot === this.pot?.mp_id ? this.savedRows.find(s => s.t === r.t && s.d === r.d)?.c || 0 : 0;
    return own.filter(n => n.t === r.t && n.d === r.d).reduce((s, n) => s + n.c, 0) + back;
  }
  tooMany(r: NoteCount): boolean { const h = this.haveOf(r); return h !== null && this.count(r) > h; }

  potLabel(p: MoneyPot): string {
    return (p.mp_type === 'Owner' ? 'My own money (owner)'
      : `${p.mp_name} — ₹${(+p.mp_balance).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`)
      + (this.seenShop ? '' : ` · ${p.mp_shop_name}`);
  }

  private count(r: NoteCount): number { return Math.max(0, Math.floor(+(r.c || 0))); }
  private parse(json: string | null): NoteCount[] {
    let saved: NoteCount[] = [];
    try { saved = JSON.parse(json || '[]'); } catch { }
    return DENOMINATIONS.map(x => ({ t: x.t, d: x.d, c: saved.find(s => s.t === x.t && +s.d === x.d)?.c ?? null }));
  }
}
