/** A money pot: cash box, change, petty cash, savings box, a bank account or the owner's money. */
export interface MoneyPot {
  mp_id: number;
  mp_shop: number;
  mp_shop_name?: string;
  mp_type: 'Cash' | 'Change' | 'Petty' | 'Savings' | 'Bank' | 'Owner';
  mp_name: string;
  mp_bank_account?: number | null;
  mp_opening_balance: number;
  mp_opening_date: string;
  mp_active_yn?: string;
  mp_ledger?: string | null;
  mp_ledger_name?: string;
  mp_sort?: number;
  mp_bf?: number;
  mp_in?: number;
  mp_out?: number;
  mp_balance: number;       // Owner: amount the shop owes the owner
  mp_last_date?: string | null;
  mp_opening_denoms?: string | null;   // JSON [{t,d,c}] notes counted for the opening balance (cash pots)
}

export interface MoneyMovement {
  mp_id: number;
  mp_name: string;
  mp_type: string;
  mv_date: string;
  mv_type: string;
  mv_description: string;
  mv_reference: string;
  mv_in: number;
  mv_out: number;
  mv_source_type: string;   // DailyCash | Expense | Purchase | Salary | Entry
  mv_source: number;
  mv_entry?: number | null;
  mv_balance: number;
}

export interface MoneyEntry {
  me_id: number;
  me_shop: number;
  me_date: string | null;
  me_kind: string;
  me_from_pot: number | null;
  me_to_pot: number | null;
  me_amount: number | null;
  me_remarks: string;
  me_denoms?: string | null;   // JSON [{t,d,c}] notes counted; the amount is their total
  me_to_denoms?: string | null;   // transfer that changes notes: notes put into the to pot
}

/** A row of the note counter: note / coin, face value, count. */
export interface NoteCount { t: 'N' | 'C'; d: number; c: number | null; }

/** Pots that hold cash, so their money can be counted by notes. */
export const CASH_POT_TYPES = ['Cash', 'Change', 'Petty', 'Savings'];

export interface JournalLine {
  je_voucher: number;
  je_date: string;
  je_voucher_type: string;
  je_section: string;
  je_line: number;
  je_account: string;
  je_group: string;
  je_debit: number;
  je_credit: number;
  je_narration: string;
}

/** Entry kinds: which pots the user picks (the owner's pot is filled in by the server). */
export const MONEY_ENTRY_KINDS: { kind: string; label: string; icon: string; from: boolean; to: boolean; hint: string }[] = [
  { kind: 'Transfer', label: 'Transfer', icon: 'fa-exchange', from: true, to: true, hint: 'Move money between pots, e.g. cash box → change, cash → bank' },
  { kind: 'Own money in', label: 'My money in', icon: 'fa-user-plus', from: false, to: true, hint: 'You put your own money into a pot — the shop owes you' },
  { kind: 'Own money spent', label: 'Paid with my money', icon: 'fa-user', from: false, to: false, hint: 'You paid a purchase or bill from your own pocket — the shop owes you' },
  { kind: 'Repay owner', label: 'Pay me back', icon: 'fa-reply', from: true, to: false, hint: 'The shop pays your money back from a pot' },
  { kind: 'Money in', label: 'Money in', icon: 'fa-arrow-down', from: false, to: true, hint: 'Other money received into a pot' },
  { kind: 'Money out', label: 'Money out', icon: 'fa-arrow-up', from: true, to: false, hint: 'Other money paid out of a pot' },
  { kind: 'Excess', label: 'Excess', icon: 'fa-plus-circle', from: false, to: true, hint: 'Counted more than the book in a pot (petty cash, change …)' },
  { kind: 'Shortage', label: 'Shortage', icon: 'fa-minus-circle', from: true, to: false, hint: 'Counted less than the book in a pot' },
];

export const POT_ICONS: { [type: string]: string } = {
  Cash: 'fa-money', Change: 'fa-circle-o', Petty: 'fa-shopping-basket', Savings: 'fa-lock', Bank: 'fa-university', Owner: 'fa-user'
};
