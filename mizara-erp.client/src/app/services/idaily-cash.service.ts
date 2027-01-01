import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { DailyCash, DailyCashBank, DailyCashFilter } from '../models/daily-cash.model';

@Injectable({
  providedIn: 'root'
})
export class IDailyCashService {
  private apiUrl = `${environment.serverHostAddress}/api/DailyCash`;
  private refreshSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getDailyCashList(filter: DailyCashFilter): Observable<DailyCash[]> {
    const body = { shop: filter.shop || 0, from_date: filter.from_date || null, to_date: filter.to_date || null };
    return this.http.post<DailyCash[]>(this.apiUrl + "/getDailyCashList", body);
  }

  // id > 0 loads that record; id = 0 loads the record for shop + date, or a new-day template.
  getDailyCash(id: number, shop: number, date: string | null): Observable<DailyCash> {
    return this.http.post<DailyCash>(this.apiUrl + "/getDailyCash", { id, shop, date: date || null });
  }

  getDailyCashBanks(id: number, shop: number, date: string | null): Observable<DailyCashBank[]> {
    return this.http.post<DailyCashBank[]>(this.apiUrl + "/getDailyCashBanks", { id, shop, date: date || null });
  }

  createOrUpdateDailyCash(d: DailyCash, banks: DailyCashBank[], closeDay: boolean, user: number): Observable<DbResult> {
    const body = {
      dc_id: d.dc_id,
      dc_shop: d.dc_shop,
      dc_date: d.dc_date || null,
      dc_opening_denoms: d.dc_opening_denoms,
      dc_closing_denoms: d.dc_closing_denoms,
      dc_erp_cash: d.dc_erp_cash || 0,
      dc_erp_bank: d.dc_erp_bank || 0,
      dc_collection_account: d.dc_collection_account || null,
      dc_bank_deposit: d.dc_bank_deposit || 0,
      dc_deposit_account: d.dc_deposit_account || null,
      dc_savings: d.dc_savings || 0,
      dc_savings_source: d.dc_savings_source,
      dc_savings_account: d.dc_savings_account || null,
      dc_remarks: d.dc_remarks,
      dc_savings_denoms: d.dc_savings_denoms ?? '[]',
      dc_deposit_denoms: d.dc_deposit_denoms ?? '[]',
      dc_banks: banks.map(b => ({
        dcb_account: b.dcb_account,
        dcb_opening_balance: b.dcb_opening_balance || 0,
        dcb_closing_balance: b.dcb_closing_balance ?? null
      })),
      dc_close_day: closeDay ? 'Y' : 'N',
      dc_upd_by: user
    };
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateDailyCash", body);
  }

  /** The shop's daily collection account: id = account (0 = none), message = its name. */
  getCollectionAccount(shop: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/getCollectionAccount", { shop, account: 0 });
  }

  setCollectionAccount(shop: number, account: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/setCollectionAccount", { shop, account: account || 0 });
  }

  deleteDailyCash(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteDailyCash", id);
  }

  get refresh$() { return this.refreshSubject.asObservable(); }
  refresh(): void { this.refreshSubject.next(); }
}
