import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { ReportParm } from '../models/report.parms.model';

@Injectable({
  providedIn: 'root'
})
export class IReportService {
  private apiUrl = `${environment.serverHostAddress}/api/Report`;

  constructor(private http: HttpClient) { }

  // One method per report SP, e.g.:
  // getSalesReport(reportParms: ReportParm): Observable<any[]> {
  //   return this.http.post<any[]>(`${this.apiUrl}/getSalesReport`, reportParms);
  // }
}
