import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { SalaryAddition, SalaryAdvance, SalaryReleaseInput, SalarySheetRow, ShopLocation, StaffPurchase, StaffSalaryFilter } from '../models/staff-salary.model';

/** HR > salary sheet, salary advances and staff purchases (api/StaffSalary). */
@Injectable({ providedIn: 'root' })
export class IStaffSalaryService {
  private apiUrl = `${environment.serverHostAddress}/api/StaffSalary`;
  private selfUrl = `${environment.serverHostAddress}/api/StaffSelf`;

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

  getSalaryAdditions(f: StaffSalaryFilter): Observable<SalaryAddition[]> {
    return this.http.post<SalaryAddition[]>(this.apiUrl + '/getSalaryAdditions', f);
  }

  createOrUpdateSalaryAddition(a: SalaryAddition): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/createOrUpdateSalaryAddition', {
      sad_id: a.sad_id, sad_employee: a.sad_employee, sad_type: a.sad_type, sad_date: a.sad_date, sad_month: a.sad_month || null,
      sad_amount: +(a.sad_amount || 0), sad_remarks: a.sad_remarks || '', sad_cre_by: a.sad_cre_by
    });
  }

  deleteSalaryAddition(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/deleteSalaryAddition', id);
  }

  // ── release / payslip / shop check-in area (api/StaffSelf) ──
  releaseSalary(r: SalaryReleaseInput): Observable<DbResult> {
    return this.http.post<DbResult>(this.selfUrl + '/releaseSalary', r);
  }

  unreleaseSalary(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.selfUrl + '/unreleaseSalary', id);
  }

  /** { slip, advances, purchases } — own slip, or any for a supervisor. */
  getSalarySlip(id: number): Observable<any> {
    return this.http.post<any>(this.selfUrl + '/getSalarySlip', id);
  }

  getShopLocations(): Observable<ShopLocation[]> {
    return this.http.post<ShopLocation[]>(this.selfUrl + '/getShopLocations', {});
  }

  updateShopLocation(s: ShopLocation): Observable<DbResult> {
    return this.http.post<DbResult>(this.selfUrl + '/updateShopLocation', s);
  }

  whatIsMyIp(): Observable<{ ip: string }> {
    return this.http.post<{ ip: string }>(this.selfUrl + '/whatIsMyIp', {});
  }
}
