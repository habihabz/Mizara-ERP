import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Attendance, AttendanceBoard, AttendanceFilter, AttendanceImportLine, AttendanceImportResult } from '../models/attendance.model';

@Injectable({
  providedIn: 'root'
})
export class IAttendanceService {
  private apiUrl = `${environment.serverHostAddress}/api/Attendance`;
  private refreshSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getAttendances(filter: AttendanceFilter): Observable<Attendance[]> {
    const body: any = { ...filter };
    if (!body.from_date) body.from_date = null;
    if (!body.to_date) body.to_date = null;
    return this.http.post<Attendance[]>(this.apiUrl + "/getAttendances", body);
  }

  getAttendance(id: number): Observable<Attendance> {
    return this.http.post<Attendance>(this.apiUrl + "/getAttendance", id);
  }

  deleteAttendance(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteAttendance", id);
  }

  createOrUpdateAttendance(a: Attendance): Observable<DbResult> {
    const body: any = {
      a_id: a.a_id,
      a_employee: a.a_employee,
      a_date: a.a_date || null,
      a_start_time: a.a_start_time || null,
      a_end_time: a.a_end_time || null,
      a_remarks: a.a_remarks,
      a_cre_by: a.a_cre_by,
      a_shop: a.a_shop || 0
    };
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateAttendance", body);
  }

  /** Today board (attendance managers): staff status, days without end time, recent corrections. */
  getAttendanceBoard(date: string | null, shop = 0): Observable<AttendanceBoard> {
    return this.http.post<AttendanceBoard>(`${environment.serverHostAddress}/api/StaffSelf/getAttendanceBoard`, { date, shop });
  }

  /** Bulk import: save=false only checks the rows; save=true saves them when none has an error. */
  importAttendance(rows: AttendanceImportLine[], save: boolean, overwrite: boolean): Observable<AttendanceImportResult[]> {
    return this.http.post<AttendanceImportResult[]>(this.apiUrl + "/importAttendance", { rows, save, overwrite });
  }

  get refresh$() { return this.refreshSubject.asObservable(); }
  refresh(): void { this.refreshSubject.next(); }
}
