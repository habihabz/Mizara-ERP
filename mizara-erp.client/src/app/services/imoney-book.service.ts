import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { JournalLine, MoneyEntry, MoneyMovement, MoneyPot } from '../models/money-book.model';

@Injectable({ providedIn: 'root' })
export class IMoneyBookService {
  private apiUrl = `${environment.serverHostAddress}/api/MoneyBook`;

  constructor(private http: HttpClient) { }

  getMoneyPots(shop: number, all = false): Observable<MoneyPot[]> {
    return this.http.post<MoneyPot[]>(this.apiUrl + '/getMoneyPots', { shop, all });
  }

  getMoneyNotes(shop: number): Observable<{ pots: any[]; rows: any[] }> {
    return this.http.post<{ pots: any[]; rows: any[] }>(this.apiUrl + '/getMoneyNotes', { shop });
  }

  getMoneyBook(shop: number, pot: number, from_date: string | null, to_date: string | null): Observable<{ pots: MoneyPot[]; rows: MoneyMovement[] }> {
    return this.http.post<{ pots: MoneyPot[]; rows: MoneyMovement[] }>(this.apiUrl + '/getMoneyBook', { shop, pot, from_date, to_date });
  }

  getJournal(shop: number, month: string): Observable<{ pots: MoneyPot[]; rows: JournalLine[] }> {
    return this.http.post<{ pots: MoneyPot[]; rows: JournalLine[] }>(this.apiUrl + '/getMoneyBookJournal', { shop, month });
  }

  getMoneyEntry(id: number): Observable<MoneyEntry> {
    return this.http.post<MoneyEntry>(this.apiUrl + '/getMoneyEntry', id);
  }

  saveMoneyPot(p: MoneyPot): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/saveMoneyPot', {
      mp_id: p.mp_id, mp_name: p.mp_name, mp_opening_balance: p.mp_opening_balance || 0,
      mp_opening_date: p.mp_opening_date, mp_active_yn: p.mp_active_yn || 'Y', mp_ledger: p.mp_ledger || '',
      mp_opening_denoms: p.mp_opening_denoms || null
    });
  }

  saveMoneyEntry(e: MoneyEntry): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/createOrUpdateMoneyEntry', e);
  }

  deleteMoneyEntry(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/deleteMoneyEntry', id);
  }
}
