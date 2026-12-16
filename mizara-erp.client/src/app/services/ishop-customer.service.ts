import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';

/** Online-shop customer accounts (ShopCustomerController): list, addresses, block / unblock. */
@Injectable({
  providedIn: 'root'
})
export class IShopCustomerService {
  private apiUrl = `${environment.serverHostAddress}/api/ShopCustomer`;

  constructor(private http: HttpClient) { }

  getShopCustomers(search: string): Observable<any[]> {
    return this.http.post<any[]>(`${this.apiUrl}/getShopCustomers`, { search });
  }
  getAddresses(id: number): Observable<any[]> {
    return this.http.post<any[]>(`${this.apiUrl}/getAddresses`, { id });
  }
  setActive(id: number, active: boolean): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/setActive`, { id, active: active ? 'Y' : 'N' });
  }
}
