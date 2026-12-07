import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { TableDetail } from '../models/table.detail.model';
import { TableRemark } from '../models/table.remark.model';

@Injectable({
  providedIn: 'root'
})
export class ITableDetailService {
  private apiUrl = `${environment.serverHostAddress}/api/TableDetail`;
  private refreshTableDetailSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getTableDetails(id:number): Observable<TableDetail[]> {
    return this.http.post<TableDetail[]>(this.apiUrl + "/getTableDetails", id);
  }

  getTableDetail(id: number): Observable<TableDetail> {
    return this.http.post<TableDetail>(this.apiUrl + "/getTableDetail", id);
  }

  deleteTableDetail(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteTableDetail", id);
  }

  createOrUpdateTableDetail(info: TableDetail): Observable<DbResult> {

    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateTableDetail", info);
  }

  getTableRemarks(): Observable<TableRemark[]> {
    return this.http.post<TableRemark[]>(this.apiUrl + "/getTableRemarks", {});
  }

  updateTableRemark(tableRemark: TableRemark): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/updateTableRemark", tableRemark);
  }

  getTableRemark(id: number): Observable<TableRemark> {
    return this.http.post<TableRemark>(this.apiUrl + "/getTableRemark", id);
  }

  updateColumnRemarks(info: TableDetail): Observable<DbResult> {

    return this.http.post<DbResult>(this.apiUrl + "/updateColumnRemarks", info);
  }

  get refreshTableDetail$() {
    return this.refreshTableDetailSubject.asObservable();
  }

  refreshTableDetail(): void {
    this.refreshTableDetailSubject.next();
  }
}
