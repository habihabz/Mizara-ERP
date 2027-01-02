// Purchase money: cash / bank taken to buy stock, settled with the purchase amount and any balance returned.
export class PurchaseAdvance {
  pa_id: number = 0;
  pa_date: string | null = null;
  pa_shop: number = 0;
  pa_shop_name: string = '';
  pa_person: string = '';
  pa_purpose: string = '';
  pa_supplier: number | null = null;
  pa_supplier_name: string = '';
  pa_cash_taken: number | null = null;
  pa_bank_taken: number | null = null;
  pa_bank_account: number | null = null;
  pa_bank_account_name: string = '';
  pa_bank_reference: string = '';
  pa_status: string = 'Open';
  pa_settle_date: string | null = null;
  pa_purchase_amount: number | null = null;
  pa_bill_no: string = '';
  pa_cash_returned: number | null = null;
  pa_bank_returned: number | null = null;
  pa_return_account: number | null = null;
  pa_pot: number | null = null;          // money book pot the cash was taken from (null = cash box)
  pa_return_pot: number | null = null;   // pot the cash balance went back to (null = the same pot)
  pa_extra_pots: string | null = null;   // extra cash from other pots: JSON [{p: pot, a: amount}], part of pa_cash_taken
  pa_take_denoms: string | null = null;    // notes taken out of the main pot: JSON [{t, d, c}]
  pa_return_denoms: string | null = null;  // notes put back in the return pot at settle: JSON [{t, d, c}]
  pa_return_account_name: string = '';
  pa_total_taken: number = 0;
  pa_total_returned: number = 0;
  pa_outstanding: number = 0;     // open: balance still in hand (taken - spent)
  pa_bill_count: number = 0;
  pa_bills_amount: number = 0;
  pa_bills_paid: number = 0;
  pa_expense_total: number = 0;
  pa_spent: number = 0;           // bills paid + trip expenses
  pa_balance: number = 0;         // taken - spent
  pa_bill_suppliers: string = '';
  pa_posted_yn: string = 'N';     // recommended ledger entry entered in the books
  pa_voucher_no: string = '';
  pa_posted_date: string | null = null;
  pa_remarks: string = '';
  pa_cre_by_name: string = '';
  pa_cre_date: string | null = null;
}

export class PurchaseAdvanceBill {
  pab_id: number = 0;
  pab_date: string | null = null;
  pab_supplier_name: string = '';
  pab_bill_no: string = '';
  pab_bill_amount: number | null = null;
  pab_paid_amount: number | null = null;
  pab_details: string = '';
  pab_file_path: string | null = null;   // stored name on the server
  pab_file_name: string | null = null;   // original file name
  uploading?: boolean;
}

/** One line of a recommended ledger voucher. */
export interface PurchaseJournalLine {
  je_row: number;
  je_view: 'Consolidated' | 'Detailed';
  je_voucher: number;
  je_date: string;
  je_voucher_type: string;   // Journal / Payment / Purchase / Receipt
  je_line: number;
  je_account: string;
  je_group: string;
  je_debit: number | null;
  je_credit: number | null;
  je_narration: string;
}

export class PurchaseAdvanceFilter {
  shop: number = 0;
  status: string = '';
  from_date: string | null = null;
  to_date: string | null = null;
}
