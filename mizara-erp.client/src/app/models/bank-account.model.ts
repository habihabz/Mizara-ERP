export class BankAccount {
  ba_id: number = 0;
  ba_name: string = '';
  ba_bank_name: string = '';
  ba_account_no: string = '';
  ba_ifsc: string = '';
  ba_branch: string = '';
  ba_type: string = 'Current';
  ba_opening_balance: number = 0;
  ba_shop: number | null = null;
  ba_shop_name: string = '';
  ba_remarks: string = '';
  ba_active_yn: string = 'Y';
  ba_ledger_balance: number = 0;
  ba_current_balance: number = 0;
  ba_balance_date: string | null = null;
  ba_total_savings: number = 0;
  ba_cre_by: number = 0;
  ba_cre_by_name: string = '';
  ba_cre_date: string | null = null;
}

export class BankLedger {
  bl_row: number = 0;
  bl_date: string | null = null;
  bl_type: string = '';
  bl_description: string = '';
  bl_shop: string | null = null;
  bl_reference: string | null = null;
  bl_debit: number | null = null;
  bl_credit: number | null = null;
  bl_balance: number = 0;
  bl_entered_balance: number | null = null;
  bl_difference: number | null = null;
}
