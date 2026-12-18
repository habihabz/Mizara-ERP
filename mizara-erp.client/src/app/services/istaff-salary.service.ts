import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { SalaryAdvance, SalarySheetRow, StaffPurchase, StaffSalaryFilter } from '../models/staff-salary.model';

/** HR > salary sheet, salary advances and staff purchases (api/StaffSalary). */
@Injectable({ providedIn: 'root' })
export class IStaffSalaryService {
  private apiUrl = `${environment.serverHostAddress}/api/StaffSalary`;

  constructor(private http: HttpClient) { }

  getSalarySheet(f: StaffSalaryFilter): Observable<SalarySheetRow[]> {
    return this.http.post<SalarySheetRow[]>(this.apiUrl + '/getSalarySheet', f);
  }

  getSalaryAdvances(f: StaffSalaryFilter): Observable<SalaryAdvance[]> {
    return this.http.post<SalaryAdvance[]>(this.apiUrl + '/getSalaryAdvances', f);
  }

  createOrUpdateSalaryAdvance(a: SalaryAdvance): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/createOrUpdateSalaryAdvance', {
      sa_id: a.sa_id, sa_employee: a.sa_employee, sa_date: a.sa_date, sa_month: a.sa_month || null,
      sa_amount: +(a.sa_amount || 0), sa_payment_mode: a.sa_payment_mode,
      sa_account: a.sa_payment_mode === 'Bank' ? a.sa_account : null, sa_remarks: a.sa_remarks || '', sa_cre_by: a.sa_cre_by
    });
  }

  deleteSalaryAdvance(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/deleteSalaryAdvance', id);
  }

  getStaffPurchases(f: StaffSalaryFilter): Observable<StaffPurchase[]> {
    return this.http.post<StaffPurchase[]>(this.apiUrl + '/getStaffPurchases', f);
  }

  createOrUpdateStaffPurchase(p: StaffPurchase): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/createOrUpdateStaffPurchase', {
      stp_id: p.stp_id, stp_employee: p.stp_employee, stp_date: p.stp_date, stp_month: p.stp_month || null,
      stp_bill_no: (p.stp_bill_no || '').trim() || null, stp_bill_id: p.stp_bill_id || null,
      stp_amount: +(p.stp_amount || 0), stp_remarks: p.stp_remarks || '', stp_cre_by: p.stp_cre_by
    });
  }

  deleteStaffPurchase(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/deleteStaffPurchase', id);
  }
}
