import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';

/** Online-shop orders (ShopOrderController): list, status, notes, refunds, Delhivery shipments. */
@Injectable({
  providedIn: 'root'
})
export class IShopOrderService {
  private apiUrl = `${environment.serverHostAddress}/api/ShopOrder`;

  constructor(private http: HttpClient) { }

  getSetup(): Observable<any> { return this.http.post<any>(`${this.apiUrl}/getSetup`, {}); }
  getShopOrders(filter: any): Observable<any[]> { return this.http.post<any[]>(`${this.apiUrl}/getShopOrders`, filter); }
  getCounts(): Observable<{ status: string, cnt: number }[]> { return this.http.post<any[]>(`${this.apiUrl}/getCounts`, {}); }
  getShopOrder(id: number): Observable<{ order: any, items: any[], events: any[] }> { return this.http.post<any>(`${this.apiUrl}/getShopOrder`, { id }); }

  updateStatus(id: number, status: string, note: string, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/updateStatus`, { id, status, note, user });
  }
  cancel(id: number, reason: string, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/cancel`, { id, reason, user });
  }
  addNote(id: number, note: string, is_public: boolean, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/addNote`, { id, note, is_public, user });
  }
  markRefunded(id: number, note: string, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/markRefunded`, { id, note, user });
  }
  updatePackage(p: { id: number, weight: number, length?: number, width?: number, height?: number, user: number }): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/updatePackage`, p);
  }
  sendToDelhivery(id: number, user: number): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/sendToDelhivery`, { id, user }); }
  refreshTracking(id: number): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/refreshTracking`, { id }); }
  cancelShipment(id: number, user: number): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/cancelShipment`, { id, user }); }
  label(id: number): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/label`, { id }); }
  requestPickup(date: string, time: string, count: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/requestPickup`, { date, time, count });
  }
}
