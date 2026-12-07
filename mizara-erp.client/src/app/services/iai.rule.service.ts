import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { AiRule } from '../models/ai.rule.model';

@Injectable({
  providedIn: 'root'
})
export class iAiRuleService {

  private apiUrl = `${environment.serverHostAddress}/api/AiRule`;
  private refreshAiRulesSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  // GET ALL AI RULES
  getAiRules(): Observable<AiRule[]> {
    return this.http.post<AiRule[]>(this.apiUrl + "/getAiRules", {});
  }

  // GET SINGLE AI RULE
  getAiRule(id: number): Observable<AiRule> {
    return this.http.post<AiRule>(this.apiUrl + "/getAiRule", id);
  }

  // DELETE RULE
  deleteAiRule(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteAiRule", id);
  }

  // CREATE OR UPDATE RULE
  createOrUpdateAiRule(rule: AiRule): Observable<DbResult> {
    rule.ar_cre_date = new Date().toISOString();
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateAiRule", rule);
  }

  // REFRESH LIST
  get refreshAiRules$() {
    return this.refreshAiRulesSubject.asObservable();
  }

  refreshAiRules(): void {
    this.refreshAiRulesSubject.next();
  }
}
