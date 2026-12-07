import { Injectable } from '@angular/core';
import { HttpClient, HttpHeaders } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { User } from '../models/user.model';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Make } from '../models/make.model';

@Injectable({
  providedIn: 'root'
})
export class IMakeService {
  private apiUrl = `${environment.serverHostAddress}/api/Make`;
  private refreshMakesSubject = new Subject<void>();
  
  constructor(private http: HttpClient) { }

  getMakes(): Observable<Make[]> {
    return this.http.post<Make[]>(this.apiUrl + "/getMakes", {});  
  }

  getMake(id: number): Observable<Make> {
    return this.http.post<Make>(this.apiUrl + "/getMake", id);  
  }

  deleteMake(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteMake", id); 
  }

  createOrUpdateMake(make: Make): Observable<DbResult> {
    make.ma_cre_date = new Date().toISOString();
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateMake", make); 
  }
  get refreshMakes$() {
    return this.refreshMakesSubject.asObservable();
  }
  refreshMakes(): void {
    this.refreshMakesSubject.next();
  }
}
