import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { ColDef, DomLayoutType, RowClassParams } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format, startOfMonth, subMonths } from 'date-fns';
import { Subscription } from 'rxjs';
import Swal from 'sweetalert2';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { DateRange } from '../../directives/date-range.directive';
import { CASH_POT_TYPES, JournalLine, MONEY_ENTRY_KINDS, MoneyEntry, MoneyMovement, MoneyPot, NoteCount, POT_ICONS } from '../../models/money-book.model';
import { DENOMINATIONS } from '../../models/daily-cash.model';
import { IuserService } from '../../services/iuser.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { IMoneyBookService } from '../../services/imoney-book.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ShopContextService } from '../../services/shop-context.service';
declare var $: any;

/**
 * Money book: where the shop's money is — cash box, change, petty cash, savings box, bank accounts —
 * and what the shop owes the owner. Movements come from Daily Cash, expenses, purchase money, salary
 * and manual entries (transfers, own money, excess / shortage). Month-end tab = journal for the offline ERP.
 */
@Component({
  selector: 'app-money-book',
  templateUrl: './money-book.component.html',
  styleUrls: ['./money-book.component.css']
})
export class MoneyBookComponent implements OnInit, OnDestroy {
  pageLink = 'money-book';
  domLayout: DomLayoutType = 'autoHeight';
  currentUser: User = new User();
  private subscription = new Subscription();

  tab: 'book' | 'journal' | 'notes' = 'book';
  shop = 0;
  from_date: string | null = null;
  to_date: string | null = null;
  pot = 0;

  pots: MoneyPot[] = [];
  rows: MoneyMovement[] = [];
  pinnedRows: any[] = [];

  kinds = MONEY_ENTRY_KINDS;
  icons = POT_ICONS;
  entry: MoneyEntry = this.blankEntry();
  saving = false;

  setupPots: SetupPot[] = [];

  month = format(startOfMonth(subMonths(new Date(), 1)), 'yyyy-MM');
  journal: JournalLine[] = [];
  journalPots: MoneyPot[] = [];
  journalPinned: any[] = [];

  @ViewChild('bookGrid') bookGrid!: AgGridAngular;
  @ViewChild('journalGrid') journalGrid!: AgGridAngular;

  constructor(
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private imoneyBook: IMoneyBookService,
    private snackBar: SnackBarService,
    public shopContext: ShopContextService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  colDefs: ColDef[] = [
    { headerName: 'Date', field: 'mv_date', width: 110, valueFormatter: p => p.node?.rowPinned ? 'Total' : this.fmtDate(p.value) },
    { headerName: 'Pot', field: 'mp_name', width: 130 },
    { headerName: 'Type', field: 'mv_type', width: 140, cellStyle: (p): any => p.node.rowPinned ? null : { color: this.typeColor(p.data), fontWeight: 'bold' } },
    { headerName: 'Description', field: 'mv_description', flex: 1, minWidth: 220 },
    { headerName: 'Reference', field: 'mv_reference', width: 150 },
    { headerName: 'In', field: 'mv_in', width: 120, valueFormatter: p => this.money(p.value, true),
      cellStyle: p => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : '#1e7e34' }) },
    { headerName: 'Out', field: 'mv_out', width: 120, valueFormatter: p => this.money(p.value, true),
      cellStyle: p => ({ textAlign: 'right', fontWeight: 'bold', color: p.node.rowPinned ? '#fff' : '#c82333' }) },
    { headerName: 'Balance', field: 'mv_balance', width: 130, valueFormatter: p => this.money(p.value),
      cellStyle: { textAlign: 'right', fontWeight: 'bold' } },
    { headerName: '', field: 'mv_entry', width: 60, sortable: false, filter: false,
      cellRenderer: (p: any) => p.value ? '<i class="fa fa-pencil text-info" title="Edit entry" style="cursor:pointer"></i>' : '' },
  ];

  journalCols: ColDef[] = [
    { headerName: 'Voucher', field: 'je_voucher', width: 95, valueFormatter: p => p.node?.rowPinned ? 'Total' : (p.data?.je_line === 1 ? '#' + p.value : '') },
    { headerName: 'Date', field: 'je_date', width: 110, valueFormatter: p => p.node?.rowPinned ? '' : (p.data?.je_line === 1 ? this.fmtDate(p.value) : '') },
    { headerName: 'Type', field: 'je_voucher_type', width: 100, valueFormatter: p => p.data?.je_line === 1 ? p.value : '' },
    { headerName: 'For', field: 'je_section', width: 160, valueFormatter: p => p.data?.je_line === 1 ? p.value : '' },
    { headerName: 'Ledger', field: 'je_account', width: 200, cellStyle: (p): any => p.data?.je_credit > 0 ? { paddingLeft: '28px' } : { fontWeight: 'bold' } },
    { headerName: 'Group', field: 'je_group', width: 150 },
    { headerName: 'Debit', field: 'je_debit', width: 120, valueFormatter: p => this.money(p.value, true), cellStyle: { textAlign: 'right' } },
    { headerName: 'Credit', field: 'je_credit', width: 120, valueFormatter: p => this.money(p.value, true), cellStyle: { textAlign: 'right' } },
    { headerName: 'Narration', field: 'je_narration', flex: 1, minWidth: 260, tooltipField: 'je_narration' },
  ];

  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };

  getRowStyle = (p: RowClassParams): any => {
    if (p.node.rowPinned) return { background: '#669999', color: '#fff', fontWeight: 'bold' };
    if (p.data?.mv_entry) return { cursor: 'pointer' };
    return undefined;
  };

  journalRowStyle = (p: RowClassParams): any => {
    if (p.node.rowPinned) return { background: '#669999', color: '#fff', fontWeight: 'bold' };
    if (p.data?.je_line === 1) return { borderTop: '2px solid #cfd8dc' };
    return undefined;
  };

  ngOnInit(): void {
    const now = new Date();
    this.from_date = format(startOfMonth(now), 'yyyy-MM-dd');
    this.to_date = format(now, 'yyyy-MM-dd');
    this.subscription.add(this.shopContext.shopId$.subscribe(id => {
      this.shop = id;
      this.pot = 0;
      this.load();
      if (this.tab === 'journal') this.loadJournal();
      if (this.tab === 'notes') this.loadNotes();
    }));
  }

  ngOnDestroy(): void { this.subscription.unsubscribe(); }

  // ─── Book ───────────────────────────────────────────────────
  get cashPots(): MoneyPot[] { return this.pots.filter(p => p.mp_type !== 'Owner'); }
  get ownerPot(): MoneyPot | undefined { return this.pots.find(p => p.mp_type === 'Owner'); }
  get totalInHand(): number { return this.cashPots.reduce((s, p) => s + (p.mp_balance || 0), 0); }
  get selectedPot(): MoneyPot | undefined { return this.pots.find(p => p.mp_id === this.pot); }
  get entryPots(): MoneyPot[] { return this.pots.filter(p => p.mp_type !== 'Owner'); }

  load(): void {
    if (!this.shop) return;
    this.imoneyBook.getMoneyBook(this.shop, this.pot, this.from_date, this.to_date).subscribe(
      res => {
        this.pots = res.pots || [];
        this.rows = res.rows || [];
        const sum = (f: (r: MoneyMovement) => number) => this.rows.reduce((s, r) => s + (f(r) || 0), 0);
        this.pinnedRows = [{ mv_in: sum(r => r.mv_in), mv_out: sum(r => r.mv_out),
                             mv_balance: this.pot ? this.selectedPot?.mp_balance : null }];
      },
      err => this.log('getMoneyBook', err)
    );
  }

  onRangeChange(range: DateRange): void {
    this.from_date = range.from;
    this.to_date = range.to;
    this.load();
  }

  pickPot(p: MoneyPot | null): void {
    if (p && this.isCashPot(p)) this.loadNotes();
    this.pot = p && this.pot !== p.mp_id ? p.mp_id : 0;
    this.load();
  }

  onRowClicked(e: any): void {
    if (e.node?.rowPinned || !e.data?.mv_entry) return;
    this.imoneyBook.getMoneyEntry(e.data.mv_entry).subscribe(
      (m: MoneyEntry) => {
        if (!m) return;
        this.entry = { ...m, me_date: m.me_date ? String(m.me_date).substring(0, 10) : null, me_remarks: m.me_remarks || '' };
        this.countFor = null;
        $('#moneyEntryModal').modal('show');
      },
      err => this.log('getMoneyEntry', err)
    );
  }

  onGridReady(grid: AgGridAngular | undefined): void { setTimeout(() => grid?.api?.sizeColumnsToFit(), 50); }

  exportBook(): void {
    const name = (this.selectedPot?.mp_name || 'all-pots').replace(/[^a-z0-9]+/gi, '-').toLowerCase();
    this.bookGrid?.api?.exportDataAsExcel({ fileName: `money-book-${name}-${this.from_date}-to-${this.to_date}.xlsx` });
  }

  // ─── Entries ────────────────────────────────────────────────
  private blankEntry(): MoneyEntry {
    return { me_id: 0, me_shop: 0, me_date: format(new Date(), 'yyyy-MM-dd'), me_kind: 'Transfer',
             me_from_pot: null, me_to_pot: null, me_amount: null, me_remarks: '', me_denoms: null, me_to_denoms: null };
  }

  get kindDef() { return this.kinds.find(k => k.kind === this.entry.me_kind) || this.kinds[0]; }

  newEntry(kind = 'Transfer'): void {
    this.loadNotes();
    this.entry = this.blankEntry();
    this.entry.me_shop = this.shop;
    this.setKind(kind);
    this.countFor = null;
    $('#moneyEntryModal').modal('show');
    setTimeout(() => $('#me_amount').focus(), 400);
  }

  setKind(kind: string): void {
    this.entry.me_kind = kind;
    const cash = this.pots.find(p => p.mp_type === 'Cash')?.mp_id || null;
    if (!this.kindDef.from) this.entry.me_from_pot = null;
    else if (!this.entry.me_from_pot) this.entry.me_from_pot = cash;
    if (!this.kindDef.to) this.entry.me_to_pot = null;
    else if (!this.entry.me_to_pot || this.entry.me_to_pot === this.entry.me_from_pot)
      this.entry.me_to_pot = this.entryPots.find(p => p.mp_id !== this.entry.me_from_pot)?.mp_id || null;
  }

  saveEntry(): void {
    const e = this.entry;
    if (!e.me_amount || e.me_amount <= 0) { this.snackBar.showError('Please enter the amount'); return; }
    if (this.kindDef.from && !e.me_from_pot) { this.snackBar.showError('Choose where the money comes from'); return; }
    if (this.kindDef.to && !e.me_to_pot) { this.snackBar.showError('Choose where the money goes'); return; }
    this.saving = true;
    this.imoneyBook.saveMoneyEntry({ ...e, me_shop: e.me_shop || this.shop }).subscribe(
      (r: DbResult) => {
        this.saving = false;
        if (r.id > 0) {
          this.snackBar.showSuccess(r.message);
          $('#moneyEntryModal').modal('hide');
          this.load();
        } else this.snackBar.showError(r.message);
      },
      err => { this.saving = false; this.snackBar.showError(err?.error?.message || 'Could not save'); this.log('saveMoneyEntry', err); }
    );
  }

  deleteEntry(): void {
    const id = this.entry.me_id;
    if (!id) return;
    Swal.fire({ title: 'Delete this entry?', text: `${this.entry.me_kind} of ${this.money(this.entry.me_amount)}`, icon: 'warning',
                showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33' })
      .then(res => {
        if (!res.isConfirmed) return;
        this.imoneyBook.deleteMoneyEntry(id).subscribe(
          (r: DbResult) => {
            if (r.id > 0) { this.snackBar.showSuccess(r.message); $('#moneyEntryModal').modal('hide'); this.load(); }
            else this.snackBar.showError(r.message);
          },
          err => this.log('deleteMoneyEntry', err)
        );
      });
  }

  // ─── Count by notes (money entries) ──
  // noteRows = notes out of the from pot (or into the only pot); toRows = notes into the to pot of a transfer that changes notes.
  countFor: 'entry' | null = null;
  noteRows: NoteCount[] = [];
  toRows: NoteCount[] = [];
  sameNotes = true;

  isCashPot(p: MoneyPot | undefined | null): boolean { return !!p && CASH_POT_TYPES.includes(p.mp_type); }

  /** Notes counted, as a short line: "500 × 3 · 100 × 4". */
  notesLine(json: string | null | undefined): string {
    return this.parseNotes(json).filter(r => (r.c || 0) > 0).map(r => `${r.d}${r.t === 'C' ? ' coin' : ''} × ${r.c}`).join(' · ');
  }

  private parseNotes(json: string | null | undefined): NoteCount[] {
    let saved: NoteCount[] = [];
    try { saved = json ? JSON.parse(json) : []; } catch { saved = []; }
    return DENOMINATIONS.map(x => ({ t: x.t, d: x.d, c: saved.find(s => s.t === x.t && s.d === x.d)?.c ?? null }));
  }

  get entryFrom(): MoneyPot | undefined { return this.kindDef.from ? this.pots.find(p => p.mp_id === this.entry.me_from_pot) : undefined; }
  get entryTo(): MoneyPot | undefined { return this.kindDef.to ? this.pots.find(p => p.mp_id === this.entry.me_to_pot) : undefined; }
  /** A transfer between two cash pots: the notes put in may differ from the notes taken out. */
  get countBothSides(): boolean { return this.entry.me_kind === 'Transfer' && this.isCashPot(this.entryFrom) && this.isCashPot(this.entryTo); }
  get countMainLabel(): string {
    if (this.entryFrom) return 'Notes out of ' + this.entryFrom.mp_name;
    if (this.entryTo) return 'Notes into ' + this.entryTo.mp_name;
    return 'Notes';
  }

  /** Notes the from pot holds now (Notes in hand), null when unknown. */
  haveOf(r: NoteCount): number | null {
    const pot = this.entryFrom;
    if (!pot || !this.isCashPot(pot) || !this.notesPots.some(p => p.mp_id === pot.mp_id)) return null;
    return this.notesRows.filter(n => n.mp_id === pot.mp_id && n.t === r.t && +n.d === r.d).reduce((s, n) => s + n.c, 0);
  }

  startCount(): void {
    if (this.countFor === 'entry') { this.countFor = null; return; }
    this.countFor = 'entry';
    this.noteRows = this.parseNotes(this.entry.me_denoms);
    this.toRows = this.parseNotes(this.entry.me_to_denoms);
    this.sameNotes = !this.entry.me_to_denoms;
    this.loadNotes();
  }

  get notesTotal(): number { return this.noteRows.reduce((s, r) => s + (r.c || 0) * r.d, 0); }
  get toNotesTotal(): number { return this.toRows.reduce((s, r) => s + (r.c || 0) * r.d, 0); }

  applyCount(): void {
    const two = this.countBothSides && !this.sameNotes;
    if ([...this.noteRows, ...(two ? this.toRows : [])].some(r => (r.c || 0) < 0 || !Number.isInteger(r.c || 0))) {
      this.snackBar.showError('Counts must be whole numbers, not negative'); return;
    }
    const pick = (rows: NoteCount[]) => rows.filter(r => (r.c || 0) > 0).map(r => ({ t: r.t, d: r.d, c: r.c }));
    const out = pick(this.noteRows);
    if (two && out.length && this.toNotesTotal !== this.notesTotal) {
      this.snackBar.showError(`Notes put in (₹${this.toNotesTotal}) must add up to the notes taken out (₹${this.notesTotal})`); return;
    }
    const into = two ? pick(this.toRows) : [];
    this.entry.me_denoms = out.length ? JSON.stringify(out) : null;
    this.entry.me_to_denoms = out.length && into.length ? JSON.stringify(into) : null;
    if (out.length) this.entry.me_amount = this.notesTotal;
    this.countFor = null;
  }

  // ─── Pots setup (names, ledgers, opening balances; cash pots counted by notes) ──
  openSetup(): void {
    this.imoneyBook.getMoneyPots(this.shop, true).subscribe(
      (data: MoneyPot[]) => {
        this.setupPots = data.map(p => ({
          ...p, mp_opening_date: String(p.mp_opening_date || '').substring(0, 10),
          notes: this.parseNotes(p.mp_opening_denoms), dirty: false, busy: false
        }));
        this.countFor = null;
        $('#moneyPotsModal').modal({ backdrop: 'static', keyboard: false });
      },
      err => this.log('getMoneyPots', err)
    );
  }

  get setupCashPots(): SetupPot[] { return this.setupPots.filter(p => this.isCashPot(p)); }
  get setupOtherPots(): SetupPot[] { return this.setupPots.filter(p => !this.isCashPot(p)); }
  get setupDirty(): number { return this.setupPots.filter(p => p.dirty).length; }

  setupNotesTotal(p: SetupPot): number { return p.notes.reduce((s, r) => s + (r.c || 0) * r.d, 0); }
  setupNoteCount(p: SetupPot): number { return p.notes.reduce((s, r) => s + (r.c || 0), 0); }

  /** A note count changed: the opening balance is the total of the notes. */
  onSetupNote(p: SetupPot): void {
    p.dirty = true;
    if (p.notes.some(r => (r.c || 0) > 0)) p.mp_opening_balance = this.setupNotesTotal(p);
  }

  clearSetupNotes(p: SetupPot): void { p.notes.forEach(r => r.c = null); p.mp_opening_balance = 0; p.dirty = true; }

  savePot(p: SetupPot, quiet = false): Promise<boolean> {
    if (p.notes.some(r => (r.c || 0) < 0 || !Number.isInteger(r.c || 0))) {
      this.snackBar.showError(`${p.mp_name}: counts must be whole numbers, not negative`); return Promise.resolve(false);
    }
    const used = this.isCashPot(p) ? p.notes.filter(r => (r.c || 0) > 0).map(r => ({ t: r.t, d: r.d, c: r.c })) : [];
    p.mp_opening_denoms = used.length ? JSON.stringify(used) : null;
    if (used.length) p.mp_opening_balance = this.setupNotesTotal(p);
    p.busy = true;
    return new Promise(resolve => this.imoneyBook.saveMoneyPot(p).subscribe(
      (r: DbResult) => {
        p.busy = false;
        if (r.id > 0) { p.dirty = false; if (!quiet) { this.snackBar.showSuccess(`${p.mp_name} saved`); this.load(); } resolve(true); }
        else { this.snackBar.showError(`${p.mp_name}: ${r.message}`); resolve(false); }
      },
      err => { p.busy = false; this.log('saveMoneyPot', err); resolve(false); }
    ));
  }

  async saveAllPots(): Promise<void> {
    let ok = true;
    for (const p of this.setupPots.filter(x => x.dirty)) ok = (await this.savePot(p, true)) && ok;
    if (ok) { this.snackBar.showSuccess('Pots saved'); $('#moneyPotsModal').modal('hide'); }
    this.load();
    if (this.tab === 'notes') this.loadNotes();
  }

  closeSetup(): void {
    if (!this.setupDirty) { $('#moneyPotsModal').modal('hide'); return; }
    Swal.fire({ title: 'Save your changes?', text: `${this.setupDirty} pot(s) changed and not saved yet.`, icon: 'question',
                showCancelButton: true, showDenyButton: true, confirmButtonText: 'Save', denyButtonText: 'Discard', cancelButtonText: 'Keep editing' })
      .then(res => {
        if (res.isConfirmed) this.saveAllPots();
        else if (res.isDenied) $('#moneyPotsModal').modal('hide');
      });
  }

  // ─── Notes in hand (last count ± money entries counted by notes) ──
  notesPots: any[] = [];
  notesRows: any[] = [];
  notesLoading = false;

  loadNotes(): void {
    this.notesLoading = true;
    this.imoneyBook.getMoneyNotes(this.shop).subscribe(
      res => { this.notesPots = res.pots || []; this.notesRows = res.rows || []; this.notesLoading = false; },
      err => { this.notesLoading = false; this.log('getMoneyNotes', err); }
    );
  }

  notesOf(id: number): any[] { return this.notesRows.filter(r => r.mp_id === id); }
  notesTotalOf(id: number): number { return this.notesOf(id).reduce((s, r) => s + (r.amount || 0), 0); }
  notesPieces(id: number): number { return this.notesOf(id).reduce((s, r) => s + (r.c || 0), 0); }
  get notesGrandTotal(): number { return this.notesPots.reduce((s, p) => s + (p.notes_total || 0), 0); }
  /** Every denomination over all cash pots of the shop. */
  get notesAll(): { t: string; d: number; c: number }[] {
    return DENOMINATIONS.map(x => ({ t: x.t, d: x.d, c: this.notesRows.filter(r => r.t === x.t && +r.d === x.d).reduce((s, r) => s + r.c, 0) }))
      .filter(x => x.c !== 0);
  }

  // ─── Month-end journal ──────────────────────────────────────
  setTab(t: 'book' | 'journal' | 'notes'): void {
    this.tab = t;
    if (t === 'journal' && !this.journal.length) this.loadJournal();
    if (t === 'notes') this.loadNotes();
  }

  loadJournal(): void {
    if (!this.shop || !this.month) return;
    this.imoneyBook.getJournal(this.shop, this.month).subscribe(
      res => {
        this.journal = res.rows || [];
        this.journalPots = res.pots || [];
        const dr = this.journal.reduce((s, r) => s + (r.je_debit || 0), 0);
        const cr = this.journal.reduce((s, r) => s + (r.je_credit || 0), 0);
        this.journalPinned = [{ je_debit: dr, je_credit: cr }];
      },
      err => this.log('getMoneyBookJournal', err)
    );
  }

  get voucherCount(): number { return new Set(this.journal.map(j => j.je_voucher)).size; }

  exportJournal(): void {
    this.journalGrid?.api?.exportDataAsExcel({
      fileName: `journal-${this.shopContext.shopName || 'shop'}-${this.month}.xlsx`.replace(/\s+/g, '-'),
      processCellCallback: p => p.column.getColId() === 'je_date' ? this.fmtDate(p.value) : p.value
    });
  }

  // ─── Helpers ────────────────────────────────────────────────
  potLabel(p: MoneyPot): string { return p.mp_type === 'Owner' ? 'Shop owes you' : (p.mp_type === 'Bank' ? 'Bank' : p.mp_type === 'Cash' ? 'Cash box' : p.mp_name); }

  fmtDate(v: any): string { return v ? format(new Date(v), 'dd MMM yyyy') : ''; }

  money(v: any, blankZero = false): string {
    if (v == null || (blankZero && Number(v) === 0)) return '';
    return Number(v).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  private typeColor(d: MoneyMovement): string {
    if (!d) return '#2A3F54';
    if (d.mv_type === 'Shortage') return '#c82333';
    if (d.mv_type === 'Excess') return '#b35600';
    return d.mv_in > 0 ? '#1e7e34' : d.mv_out > 0 ? '#c82333' : '#2A3F54';
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) this.ierrorLog.createLog(this.pageLink, action, error?.message, this.currentUser.u_id);
  }
}

/** A pot in the setup dialog: its note counter and whether it has unsaved changes. */
interface SetupPot extends MoneyPot { notes: NoteCount[]; dirty: boolean; busy: boolean; }
