export class Expense {
  ex_id: number = 0;
  ex_date: string | null = null;
  ex_shop: number = 0;
  ex_shop_name: string = '';
  ex_category: number | null = null;
  ex_category_name: string = '';
  ex_description: string = '';
  ex_paid_to: string = '';
  ex_amount: number | null = null;
  ex_payment_mode: string = 'Cash';
  ex_account: number | null = null;
  ex_account_name: string = '';
  ex_reference: string = '';
  ex_remarks: string = '';
  ex_purchase_advance: number | null = null;   // paid out of purchase money (ex_payment_mode 'Purchase')
  ex_pot: number | null = null;   // money book pot it was paid from (null = cash box)
  ex_cre_by_name: string = '';
  ex_cre_date: string | null = null;
}

export class ExpenseFilter {
  shop: number = 0;
  category: number = 0;
  payment_mode: string = '';
  account: number = 0;
  from_date: string | null = null;
  to_date: string | null = null;
}
