import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { Chat } from '../models/chat.model';

@Injectable({
  providedIn: 'root'
})
export class ChatGptService {

  private apiUrl = `${environment.serverHostAddress}/api/chat`;

  constructor(private http: HttpClient) { }

  // ⭐ Updated to include userId
  askQuestion(message: string, sessionId: string, userId: number): Observable<any> {
    return this.http.post(`${this.apiUrl}/ask`, {
      message: message,
      sessionId: sessionId,
      userId: userId
    });
  }
  clearCache(): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/clearCache`, {});
  }

  savePrompt(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/savePrompt`, id);
  }
  clearSavedPrompt(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/clearSavedPrompt`, id);
  }
  reportPrompt(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/reportPrompt`, id);
  }

  getMySavedChats(id:number): Observable<Chat[]> {
    return this.http.post<Chat[]>(this.apiUrl + "/getMySavedChats", id);
  }

}
