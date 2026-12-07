import { Injectable } from '@angular/core';
import { HttpClient, HttpHeaders } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { User } from '../models/user.model';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Shop } from '../models/shop.model';

@Injectable({
  providedIn: 'root'
})
export class IShopService {
  private apiUrl = `${environment.serverHostAddress}/api/Shop`;
  private refreshShopsSubject = new Subject<void>();
  
  constructor(private http: HttpClient) { }

  getShops(): Observable<Shop[]> {
    return this.http.post<Shop[]>(this.apiUrl + "/getShops", {});  
  }
  

  getShop(id: number): Observable<Shop> {
    return this.http.post<Shop>(this.apiUrl + "/getShop", id);  
  }

  deleteShop(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteShop", id); 
  }

  createOrUpdateShop(shop: Shop): Observable<DbResult> {
    shop.s_cre_date = new Date().toISOString();
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateShop", shop); 
  }
  get refreshShops$() {
    return this.refreshShopsSubject.asObservable();
  }
  refreshShops(): void {
    this.refreshShopsSubject.next();
  }
}
