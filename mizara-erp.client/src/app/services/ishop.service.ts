import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Shop, ShopDocument, ShopFileResult } from '../models/shop.model';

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
    const body: any = { ...shop, s_cre_date: new Date().toISOString() };
    for (const k of ['s_licence_expiry', 's_shop_est_expiry']) if (!body[k]) body[k] = null;
    body.s_bank_account = +body.s_bank_account || null;
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateShop", body);
  }

  // ───── Legal documents (admin or Option "ShopDocuments") ─────
  canSeeDocuments(): Observable<{ allowed: boolean }> {
    return this.http.post<{ allowed: boolean }>(this.apiUrl + "/canSeeDocuments", {});
  }

  getShopDocuments(shop = 0): Observable<ShopDocument[]> {
    return this.http.post<ShopDocument[]>(this.apiUrl + "/getShopDocuments", { shop });
  }

  createOrUpdateShopDocument(d: ShopDocument): Observable<DbResult> {
    const body: any = { ...d };
    for (const k of ['sd_issue_date', 'sd_expiry_date', 'sd_cre_date', 'sd_upd_date']) if (!body[k]) body[k] = null;
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateShopDocument", body);
  }

  deleteShopDocument(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteShopDocument", id);
  }

  uploadShopDocument(file: File): Observable<ShopFileResult> {
    const form = new FormData();
    form.append('file', file, file.name);
    return this.http.post<ShopFileResult>(this.apiUrl + "/uploadShopDocument", form);
  }

  getShopDocumentFile(id: number): Observable<Blob> {
    return this.http.post(this.apiUrl + "/getShopDocumentFile", id, { responseType: 'blob' });
  }

  get refreshShops$() {
    return this.refreshShopsSubject.asObservable();
  }
  refreshShops(): void {
    this.refreshShopsSubject.next();
  }
}
