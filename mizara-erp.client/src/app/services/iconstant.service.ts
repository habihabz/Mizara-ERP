import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { AppConstant } from '../models/constant.model';

@Injectable({
  providedIn: 'root'
})
export class IConstantService {
  private apiUrl = `${environment.serverHostAddress}/api/Constant`;
  private refreshConstantsSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getConstants(): Observable<AppConstant[]> {
    return this.http.post<AppConstant[]>(`${this.apiUrl}/getConstants`, {});
  }

  getConstant(id: number): Observable<AppConstant> {
    return this.http.post<AppConstant>(`${this.apiUrl}/getConstant`, id);
  }

  getConstantByKey(key: string): Observable<AppConstant> {
    return this.http.post<AppConstant>(`${this.apiUrl}/getConstantByKey`, JSON.stringify(key), {
      headers: { 'Content-Type': 'application/json' }
    });
  }

  createOrUpdateConstant(constant: AppConstant): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateConstant`, constant);
  }

  updateConstantValue(constant: AppConstant): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/updateConstantValue`, constant);
  }

  deleteConstant(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteConstant`, id);
  }

  get refreshConstants$() {
    return this.refreshConstantsSubject.asObservable();
  }

  refreshConstants(): void {
    this.refreshConstantsSubject.next();
  }
}
