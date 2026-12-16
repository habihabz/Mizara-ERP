export class PayrollReport {
  p_employee: number = 0;
  p_employee_code: string = '';
  p_employee_name: string = '';
  p_shop: number = 0;
  p_shop_name: string = '';
  p_pay_type: string = '';
  p_rate: number | null = null;
  p_days_worked: number = 0;
  p_total_hours: number = 0;
  p_payable: number = 0;
}

export class PayrollFilter {
  employee: number = 0;
  shop: number = 0;
  pay_type: string = '';
  from_date: string | null = null;
  to_date: string | null = null;
}
