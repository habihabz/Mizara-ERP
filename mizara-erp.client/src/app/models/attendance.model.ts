export class Attendance {
  a_id: number = 0;
  a_employee: number = 0;
  a_employee_code: string = '';
  a_employee_name: string = '';
  a_shop: number = 0;
  a_shop_name: string = '';
  a_pay_type: string = '';
  a_salary: number | null = null;
  a_date: string | null = null;
  a_start_time: string = '';
  a_end_time: string | null = null;
  a_hours: number | null = null;
  a_remarks: string = '';
  a_cre_by: number = 0;
  a_cre_by_name: string = '';
  a_cre_date: string = '';
}

export class AttendanceFilter {
  employee: number = 0;
  from_date: string | null = null;
  to_date: string | null = null;
}
