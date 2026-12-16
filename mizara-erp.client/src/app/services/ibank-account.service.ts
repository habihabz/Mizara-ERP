import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { BankAccount, BankLedger } from '../models/bank-account.model';

@Injectable({
  providedIn: 'root'
})
export class IBankAccountService {
  private apiUrl = `${environment.serverHostAddress}/api/BankAccount`;
  private refreshSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getBankAccounts(shop: number = 0): Observable<BankAccount[]> {
    return this.http.post<BankAccount[]>(this.apiUrl + "/getBankAccounts", shop);
  }

  getBankAccount(id: number): Observable<BankAccount> {
    return this.http.post<BankAccount>(this.apiUrl + "/getBankAccount", id);
  }

  createOrUpdateBankAccount(b: BankAccount): Observable<DbResult> {
    const body = {
      ba_id: b.ba_id,
      ba_name: b.ba_name,
      ba_bank_name: b.ba_bank_name,
      ba_account_no: b.ba_account_no,
      ba_ifsc: b.ba_ifsc,
      ba_branch: b.ba_branch,
      ba_type: b.ba_type,
      ba_opening_balance: b.ba_opening_balance || 0,
      ba_shop: b.ba_shop || null,
      ba_remarks: b.ba_remarks,
      ba_active_yn: b.ba_active_yn,
      ba_cre_by: b.ba_cre_by
    };
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateBankAccount", body);
  }

  deleteBankAccount(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteBankAccount", id);
  }

  getBankLedger(account: number, from_date: string | null, to_date: string | null): Observable<BankLedger[]> {
    return this.http.post<BankLedger[]>(this.apiUrl + "/getBankLedger",
      { account, from_date: from_date || null, to_date: to_date || null });
  }

  get refresh$() { return this.refreshSubject.asObservable(); }
  refresh(): void { this.refreshSubject.next(); }
}
