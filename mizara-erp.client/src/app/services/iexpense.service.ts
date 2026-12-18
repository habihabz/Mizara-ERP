import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { Expense, ExpenseFilter } from '../models/expense.model';

@Injectable({
  providedIn: 'root'
})
export class IExpenseService {
  private apiUrl = `${environment.serverHostAddress}/api/Expense`;
  private refreshSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getExpenses(f: ExpenseFilter): Observable<Expense[]> {
    const body = {
      shop: f.shop || 0,
      category: f.category || 0,
      payment_mode: f.payment_mode || '',
      account: f.account || 0,
      from_date: f.from_date || null,
      to_date: f.to_date || null
    };
    return this.http.post<Expense[]>(this.apiUrl + "/getExpenses", body);
  }

  getExpense(id: number): Observable<Expense> {
    return this.http.post<Expense>(this.apiUrl + "/getExpense", id);
  }

  createOrUpdateExpense(e: Expense, user: number): Observable<DbResult> {
    const body = {
      ex_id: e.ex_id,
      ex_date: e.ex_date || null,
      ex_shop: e.ex_shop || 0,
      ex_category: e.ex_category || null,
      ex_description: e.ex_description,
      ex_paid_to: e.ex_paid_to,
      ex_amount: e.ex_amount || 0,
      ex_payment_mode: e.ex_payment_mode,
      ex_account: e.ex_payment_mode === 'Bank' ? (e.ex_account || null) : null,
      ex_pot: e.ex_payment_mode === 'Cash' ? (e.ex_pot || 0) : null,   // money book pot (0 = cash box)
      ex_reference: e.ex_reference,
      ex_remarks: e.ex_remarks,
      ex_upd_by: user
    };
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateExpense", body);
  }

  deleteExpense(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteExpense", id);
  }

  get refresh$() { return this.refreshSubject.asObservable(); }
  refresh(): void { this.refreshSubject.next(); }
}
