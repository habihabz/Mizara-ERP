import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Employee } from '../models/employee.model';

@Injectable({
  providedIn: 'root'
})
export class IEmployeeService {
  private apiUrl = `${environment.serverHostAddress}/api/Employee`;
  private refreshEmployeesSubject = new Subject<void>();

  /** Date fields the API binds to DateTime? — '' must be sent as null. */
  private dateFields: (keyof Employee)[] = ['e_join_date', 'e_passport_expiry', 'e_visa_expiry'];

  constructor(private http: HttpClient) { }

  getEmployees(): Observable<Employee[]> {
    return this.http.post<Employee[]>(this.apiUrl + "/getEmployees", {});
  }

  getEmployee(id: number): Observable<Employee> {
    return this.http.post<Employee>(this.apiUrl + "/getEmployee", id);
  }

  deleteEmployee(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteEmployee", id);
  }

  createOrUpdateEmployee(employee: Employee): Observable<DbResult> {
    const body: any = { ...employee, e_cre_date: new Date().toISOString() };
    this.dateFields.forEach(f => { if (!body[f]) body[f] = null; });
    if (body.e_salary === '' || body.e_salary === undefined) body.e_salary = null;
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateEmployee", body);
  }

  get refreshEmployees$() {
    return this.refreshEmployeesSubject.asObservable();
  }

  refreshEmployees(): void {
    this.refreshEmployeesSubject.next();
  }
}
