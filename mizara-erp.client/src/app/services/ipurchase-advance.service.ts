import { Injectable } from '@angular/core';
import { HttpClient, HttpHeaders } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { Expense } from '../models/expense.model';
import { PurchaseAdvance, PurchaseAdvanceBill, PurchaseAdvanceFilter, PurchaseJournalLine } from '../models/purchase-advance.model';

export interface BillFileResult { file_path: string; file_name: string; message: string; }

@Injectable({
  providedIn: 'root'
})
export class IPurchaseAdvanceService {
  private apiUrl = `${environment.serverHostAddress}/api/PurchaseAdvance`;
  private refreshSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getPurchaseAdvances(f: PurchaseAdvanceFilter): Observable<PurchaseAdvance[]> {
    const body = {
      shop: f.shop || 0,
      status: f.status || '',
      from_date: f.from_date || null,
      to_date: f.to_date || null
    };
    return this.http.post<PurchaseAdvance[]>(this.apiUrl + "/getPurchaseAdvances", body);
  }

  getPurchaseAdvance(id: number): Observable<PurchaseAdvance> {
    return this.http.post<PurchaseAdvance>(this.apiUrl + "/getPurchaseAdvance", id);
  }

  getPurchaseAdvanceBills(id: number, silent = false): Observable<PurchaseAdvanceBill[]> {
    return this.http.post<PurchaseAdvanceBill[]>(this.apiUrl + "/getPurchaseAdvanceBills", id, this.opts(silent));
  }

  getPurchaseAdvanceExpenses(id: number, silent = false): Observable<Expense[]> {
    return this.http.post<Expense[]>(this.apiUrl + "/getPurchaseAdvanceExpenses", id, this.opts(silent));
  }

  createOrUpdatePurchaseAdvance(p: PurchaseAdvance, bills: PurchaseAdvanceBill[], expenses: Expense[],
                                settle: boolean, user: number, silent = false): Observable<DbResult> {
    const bankTaken = p.pa_bank_taken || 0;
    const bankReturned = settle ? (p.pa_bank_returned || 0) : 0;
    const body = {
      pa_id: p.pa_id,
      pa_date: p.pa_date || null,
      pa_shop: p.pa_shop || 0,
      pa_person: p.pa_person,
      pa_purpose: p.pa_purpose,
      pa_supplier: p.pa_supplier || null,
      pa_cash_taken: p.pa_cash_taken || 0,
      pa_bank_taken: bankTaken,
      pa_bank_account: bankTaken > 0 ? (p.pa_bank_account || null) : null,
      pa_bank_reference: p.pa_bank_reference,
      settle: settle ? 'Y' : 'N',
      pa_settle_date: settle ? (p.pa_settle_date || null) : null,
      pa_cash_returned: settle ? (p.pa_cash_returned || 0) : 0,
      pa_bank_returned: bankReturned,
      pa_return_account: bankReturned > 0 ? (p.pa_return_account || null) : null,
      pa_pot: p.pa_pot || 0,
      pa_return_pot: settle ? (p.pa_return_pot || 0) : 0,
      pa_extra_pots: p.pa_extra_pots ?? '[]',
      pa_take_denoms: p.pa_take_denoms ?? '[]',
      pa_return_denoms: p.pa_return_denoms ?? '[]',
      pa_remarks: p.pa_remarks,
      pa_upd_by: user,
      bills: bills.map(b => ({
        pab_id: b.pab_id || 0,
        pab_date: b.pab_date || p.pa_date || null,
        pab_supplier_name: b.pab_supplier_name,
        pab_bill_no: b.pab_bill_no,
        pab_bill_amount: b.pab_bill_amount || 0,
        pab_paid_amount: b.pab_paid_amount || 0,
        pab_details: b.pab_details,
        pab_file_path: b.pab_file_path,
        pab_file_name: b.pab_file_name
      })),
      expenses: expenses.map(e => ({
        ex_id: e.ex_id || 0,
        ex_date: e.ex_date || p.pa_date || null,
        ex_shop: p.pa_shop || 0,
        ex_category: e.ex_category || null,
        ex_description: e.ex_description,
        ex_paid_to: e.ex_paid_to,
        ex_amount: e.ex_amount || 0,
        ex_reference: e.ex_reference
      }))
    };
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdatePurchaseAdvance", body, this.opts(silent));
  }

  deletePurchaseAdvance(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deletePurchaseAdvance", id);
  }

  getPurchaseAdvanceJournal(id: number): Observable<PurchaseJournalLine[]> {
    return this.http.post<PurchaseJournalLine[]>(this.apiUrl + "/getPurchaseAdvanceJournal", id);
  }

  markPurchaseAdvancePosted(id: number, posted: boolean, voucherNo: string | null, postedDate: string | null, user: number): Observable<DbResult> {
    const body = { id, posted: posted ? 'Y' : 'N', voucher_no: voucherNo || null, posted_date: postedDate || null, user };
    return this.http.post<DbResult>(this.apiUrl + "/markPurchaseAdvancePosted", body);
  }

  uploadBill(file: File): Observable<BillFileResult> {
    const form = new FormData();
    form.append('file', file, file.name);
    return this.http.post<BillFileResult>(this.apiUrl + "/uploadBill", form);
  }

  getBillFile(filePath: string): Observable<Blob> {
    return this.http.post(this.apiUrl + "/getBillFile", { file_path: filePath }, { responseType: 'blob' });
  }

  /** Background (autosave) calls skip the global loading spinner. */
  private opts(silent: boolean) {
    return silent ? { headers: new HttpHeaders({ 'X-Skip-Loader': 'true' }) } : {};
  }

  get refresh$() { return this.refreshSubject.asObservable(); }
  refresh(): void { this.refreshSubject.next(); }
}
