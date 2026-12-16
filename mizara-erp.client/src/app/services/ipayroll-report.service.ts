import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { PayrollReport, PayrollFilter } from '../models/payroll-report.model';

@Injectable({
  providedIn: 'root'
})
export class IPayrollReportService {
  private apiUrl = `${environment.serverHostAddress}/api/PayrollReport`;

  constructor(private http: HttpClient) { }

  getPayrollReport(filter: PayrollFilter): Observable<PayrollReport[]> {
    const body: any = { ...filter };
    if (!body.from_date) body.from_date = null;
    if (!body.to_date) body.to_date = null;
    if (!body.pay_type) body.pay_type = '';
    return this.http.post<PayrollReport[]>(this.apiUrl + "/getPayrollReport", body);
  }
}
