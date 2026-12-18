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
  // self check-in and corrections
  a_self_yn: string | null = null;
  a_start_method: string | null = null;      // Supervisor / GPS / Wi-Fi
  a_start_distance_m: number | null = null;
  a_end_method: string | null = null;
  a_corrected_yn: string | null = null;      // Y = a time was changed after it was entered
  a_orig_start: string | null = null;        // times first entered
  a_orig_end: string | null = null;
  a_upd_by_name: string | null = null;
  a_upd_date: string | null = null;
}

export class AttendanceFilter {
  employee: number = 0;
  from_date: string | null = null;
  to_date: string | null = null;
}

/** dbo.getAttendanceBoard: every active staff member on a day, earlier days without an end time, recent corrections. */
export interface AttendanceBoard {
  staff: {
    e_id: number; e_code: string; e_name: string; e_shop: number; shop_name: string; home_shop_name: string; e_pay_type: string;
    a_id: number | null; a_start_time: string | null; a_end_time: string | null; a_hours: number | null;
    a_start_method: string | null; a_start_distance_m: number | null; a_self_yn: string | null; a_corrected_yn: string | null;
    a_remarks: string | null; a_orig_start: string | null; a_orig_end: string | null;
    status: 'Not started' | 'Working' | 'Finished';
  }[];
  openDays: { a_id: number; a_date: string; a_employee: number; e_code: string; e_name: string; shop_name: string; a_start_time: string; a_start_method: string }[];
  corrections: { a_id: number; a_date: string; e_name: string; a_orig_start: string | null; a_orig_end: string | null;
    a_start_time: string; a_end_time: string | null; a_start_method: string; corrected_by: string; corrected_on: string; a_remarks: string | null }[];
}

/** One row read from the attendance Excel file (sent to Attendance/importAttendance). */
export interface AttendanceImportLine {
  row: number;
  code: string;
  date: string;
  start: string;
  end: string;
  shop: string;
  remarks: string;
}

/** Checked import row. ai_status: New / Update / Skip / Error. */
export interface AttendanceImportResult {
  ai_row: number;
  ai_employee: number | null;
  ai_employee_name: string | null;
  ai_date: string | null;
  ai_start: string | null;
  ai_end: string | null;
  ai_shop_name: string | null;
  ai_status: string;
  ai_message: string | null;
}
