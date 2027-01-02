export class SalaryAdvance {
  sa_id: number = 0;
  sa_employee: number = 0;
  sa_employee_code: string = '';
  sa_employee_name: string = '';
  sa_date: string | null = null;
  sa_month: string | null = null;
  sa_amount: number | null = null;
  sa_payment_mode: string = 'Cash';
  sa_account: number | null = null;
  sa_account_name: string = '';
  sa_remarks: string = '';
  sa_cre_by: number = 0;
  sa_cre_by_name: string = '';
  sa_pot: number | null = null;        // cash: money book pot (null = cash box)
  sa_pot_name: string = '';
  sa_denoms: string | null = null;     // notes handed over: JSON [{t,d,c}]
}

export class StaffPurchase {
  stp_id: number = 0;
  stp_employee: number = 0;
  stp_employee_code: string = '';
  stp_employee_name: string = '';
  stp_date: string | null = null;
  stp_month: string | null = null;
  stp_bill_no: string = '';
  stp_bill_id: number | null = null;
  stp_amount: number | null = null;
  stp_remarks: string = '';
  stp_cre_by: number = 0;
  stp_cre_by_name: string = '';
}

/** Incentive or bonus added to the salary of sad_month (paid with it). */
export class SalaryAddition {
  sad_id: number = 0;
  sad_employee: number = 0;
  sad_employee_code: string = '';
  sad_employee_name: string = '';
  sad_type: 'Incentive' | 'Bonus' = 'Incentive';
  sad_date: string | null = null;
  sad_month: string | null = null;
  sad_amount: number | null = null;
  sad_remarks: string = '';
  sad_cre_by: number = 0;
  sad_cre_by_name: string = '';
}

export interface SalarySheetRow {
  ss_employee: number;
  ss_employee_code: string;
  ss_employee_name: string;
  ss_designation: string;
  ss_shop: number;
  ss_shop_name: string;
  ss_pay_type: string;
  ss_rate: number;
  ss_month: string;
  ss_days: number;
  ss_hours: number;
  ss_open_days: number;
  ss_gross: number;
  ss_advances: number;
  ss_advance_count: number;
  ss_purchases: number;
  ss_purchase_count: number;
  ss_incentives: number;
  ss_bonus: number;
  ss_addition_count: number;
  ss_net: number;
  /** Set when the month is released (payslip); the figures are then frozen. */
  ss_release_id?: number | null;
  ss_paid_date?: string | null;
  ss_paid_mode?: string | null;
  ss_paid_from?: string | null;     // money book pot or bank account
  ss_paid_denoms?: string | null;   // notes handed over: JSON [{t,d,c}]
}

export class StaffSalaryFilter {
  employee: number = 0;
  shop: number = 0;
  /** yyyy-MM ('' = all months for lists, current month for the salary sheet) */
  month: string = '';
}

/** Release (pay) a month's salary — freezes it as a payslip and locks the month. */
export interface SalaryReleaseInput {
  employee: number;
  month: string;            // yyyy-MM
  paid_mode: 'Cash' | 'Bank';
  account: number | null;
  paid_date: string;        // yyyy-MM-dd
  remarks: string;
  pot: number | null;       // cash: money book pot
  denoms: string | null;    // notes handed over: JSON [{t,d,c}] (cash pots)
  amount: number | null;    // money actually paid; above the net = added as extra_type
  extra_type: 'Incentive' | 'Bonus' | null;
  net: number | null;       // net shown to the user (refused when it changed since)
}

/** Shop geofence for staff self check-in (GPS pin + allowed metres, or the shop internet public IPs). */
export interface ShopLocation {
  s_id: number;
  s_name: string;
  s_active_yn: string;
  s_latitude: number | null;
  s_longitude: number | null;
  s_geofence_m: number;
  s_wifi_ips: string | null;
  s_staff_count: number;
}
