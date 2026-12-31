export class DailyCash {
  dc_id: number = 0;
  dc_shop: number = 0;
  dc_shop_name: string = '';
  dc_date: string | null = null;
  dc_status: string = 'Open';
  dc_opening_denoms: string | null = null;
  dc_opening_cash: number = 0;
  dc_closing_denoms: string | null = null;
  dc_closing_cash: number | null = null;
  dc_erp_cash: number | null = 0;
  dc_erp_bank: number | null = 0;
  dc_collection_account: number | null = null;
  dc_collection_account_name: string = '';
  dc_expenses: number = 0;        // cash expenses — from the Expenses page, read-only here
  dc_bank_expenses: number = 0;   // expenses paid from the day's bank accounts
  dc_purchase_cash: number = 0;   // purchase money: cash taken - cash returned that day (from Purchase Money)
  dc_purchase_bank: number = 0;   // purchase money: bank taken - bank returned that day
  dc_other_cash: number = 0;      // money book: salary, transfers, owner money in / out of the cash box that day
  dc_other_bank: number = 0;      // money book: same for the tracked bank accounts
  dc_bank_deposit: number | null = 0;
  dc_deposit_account: number | null = null;
  dc_deposit_account_name: string = '';
  dc_savings: number | null = 0;
  dc_savings_source: string = 'Cash';
  dc_savings_account: number | null = null;
  dc_savings_account_name: string = '';
  dc_savings_target: number = 0;
  dc_bank_opening: number = 0;
  dc_bank_closing: number | null = null;
  dc_expected_cash: number | null = null;
  dc_cash_difference: number | null = null;
  dc_opening_difference: number | null = null;   // counted at day open − money book cash box (money book)
  dc_savings_denoms: string | null = null;       // notes moved to savings at close (JSON [{t,d,c}])
  dc_deposit_denoms: string | null = null;       // notes deposited to the bank at close
  dc_expected_bank: number | null = null;
  dc_bank_difference: number | null = null;
  dc_remarks: string = '';
  dc_cre_by_name: string = '';
  dc_closed_by_name: string = '';
  dc_closed_date: string | null = null;
}

export class DailyCashBank {
  dcb_account: number = 0;
  dcb_account_name: string = '';
  dcb_bank_name: string = '';
  dcb_account_type: string = '';
  dcb_opening_balance: number | null = 0;
  dcb_closing_balance: number | null = null;
}

export class DailyCashFilter {
  shop: number = 0;
  from_date: string | null = null;
  to_date: string | null = null;
}

// One row of the cash count table. t = N(ote) / C(oin); d = face value.
export interface Denomination {
  t: 'N' | 'C';
  d: number;
  open: number | null;
  close: number | null;   // counted in the drawer at close, before moving notes
  sav: number | null;     // moved to savings at close
  dep: number | null;     // deposited to the bank at close
}

// Indian Rupee notes and coins in circulation.
export const DENOMINATIONS: { t: 'N' | 'C'; d: number }[] = [
  { t: 'N', d: 500 }, { t: 'N', d: 200 }, { t: 'N', d: 100 }, { t: 'N', d: 50 },
  { t: 'N', d: 20 }, { t: 'N', d: 10 },
  { t: 'C', d: 20 }, { t: 'C', d: 10 }, { t: 'C', d: 5 }, { t: 'C', d: 2 }, { t: 'C', d: 1 },
];
