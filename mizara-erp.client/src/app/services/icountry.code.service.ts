import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { CountryCode } from '../models/country.code.model';

@Injectable({
  providedIn: 'root'
})
export class ICountryCodeSerivice {
  private apiUrl = `${environment.serverHostAddress}/api/CountryCode`;
  private refreshCountryCodesSubject = new Subject<void>();

  constructor(private http: HttpClient) { }

  getCountryCodes(): Observable<CountryCode[]> {
    return this.http.post<CountryCode[]>(this.apiUrl + "/getCountryCodes", {});
  }

  getCountryCode(id: number): Observable<CountryCode> {
    return this.http.post<CountryCode>(this.apiUrl + "/getCountryCode", id);
  }

  deleteCountryCode(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + "/deleteCountryCode", id);
  }

  createOrUpdateCountryCode(countryCode: CountryCode): Observable<DbResult> {
    countryCode.cc_cre_date = new Date().toISOString();
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateCountryCode", countryCode);
  }



  get refreshCountryCodes$() {
    return this.refreshCountryCodesSubject.asObservable();
  }

  refreshCountryCodes(): void {
    this.refreshCountryCodesSubject.next();
  }
}
