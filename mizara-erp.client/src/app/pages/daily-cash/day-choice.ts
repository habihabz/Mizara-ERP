import { format, subDays } from 'date-fns';

/** Until this hour the evening's day is still being closed: an open yesterday stays on the page after midnight. */
export const NIGHT_ENDS_AT = 6;

export const isNight = (now: Date): boolean => now.getHours() < NIGHT_ENDS_AT;

/**
 * Which day the Daily Cash page starts on, and the last earlier day still waiting to be closed.
 * After midnight (before 6 am) that is yesterday while it is open and today has not been opened; otherwise today.
 */
export function chooseDay(now: Date, rows: { dc_date: string | null; dc_status: string }[]): { day: string; pending: string } {
  const today = format(now, 'yyyy-MM-dd');
  const yesterday = format(subDays(now, 1), 'yyyy-MM-dd');
  const of = (r: { dc_date: string | null }) => (r.dc_date || '').substring(0, 10);
  const pending = rows.filter(r => r.dc_status === 'Open' && of(r) && of(r) < today).map(of).sort().pop() || '';
  const todayOpened = rows.some(r => of(r) === today);
  return { day: isNight(now) && !todayOpened && pending === yesterday ? yesterday : today, pending };
}

export interface HandTotal { start: number; sales: number; expenses: number; other: number; cash: number; bank: number; total: number; }

/**
 * Money in hand at the end of a day from getMoneyBook(shop, 0, day, day): every cash pot + every bank account
 * (not the owner's money). start + sales - expenses + other = total. null before the money book starts.
 */
export function handTotal(day: string, pots: any[], rows: any[]): HandTotal | null {
  const own = (pots || []).filter(p => p.mp_type !== 'Owner' && String(p.mp_opening_date || '').substring(0, 10) <= day);
  if (!own.length) return null;
  const ids = new Set(own.map(p => p.mp_id));
  const sum = (a: any[], f: (x: any) => number) => Math.round(a.reduce((s, x) => s + (+f(x) || 0), 0) * 100) / 100;
  const mine = (rows || []).filter(m => ids.has(m.mp_id));
  const start = sum(own, p => p.mp_bf);
  const sales = sum(mine.filter(m => m.mv_source_type === 'DailyCash' && m.mv_sort === 1), m => m.mv_in - m.mv_out);
  const expenses = sum(mine.filter(m => m.mv_source_type === 'Expense'), m => m.mv_out - m.mv_in);
  const cash = sum(own.filter(p => p.mp_type !== 'Bank'), p => p.mp_balance);
  const bank = sum(own.filter(p => p.mp_type === 'Bank'), p => p.mp_balance);
  const total = sum([cash, bank], x => x);
  return { start, sales, expenses, cash, bank, total, other: sum([total, -start, -sales, expenses], x => x) };
}
