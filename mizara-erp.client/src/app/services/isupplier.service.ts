import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { User } from '../models/user.model';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Supplier } from '../models/supplier.model'; // Updated import

@Injectable({
  providedIn: 'root'
})
export class ISupplierService { // Updated class name
  private apiUrl = `${environment.serverHostAddress}/api/Supplier`; // Updated URL
  private refreshSuppliersSubject = new Subject<void>(); // Updated Subject name
  
  constructor(private http: HttpClient) { }

  getSuppliers(): Observable<Supplier[]> { // Updated method
    return this.http.post<Supplier[]>(this.apiUrl + "/getSuppliers", {}); // Updated URL
  }

  getSupplier(id: number): Observable<Supplier> { // Updated method
    return this.http.post<Supplier>(this.apiUrl + "/getSupplier", id); // Updated URL
  }

  deleteSupplier(id: number): Observable<DbResult> { // Updated method
    return this.http.post<DbResult>(this.apiUrl + "/deleteSupplier", id); // Updated URL
  }

  createOrUpdateSupplier(supplier: Supplier): Observable<DbResult> { // Updated method
    supplier.s_cre_date = new Date().toISOString(); // Updated property name
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateSupplier", supplier); // Updated URL
  }

  get refreshSuppliers$() { // Updated property
    return this.refreshSuppliersSubject.asObservable();
  }

  refreshSuppliers(): void { // Updated method
    this.refreshSuppliersSubject.next();
  }
}
