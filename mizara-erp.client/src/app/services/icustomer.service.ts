import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { User } from '../models/user.model';
import { DbResult } from '../models/dbresult.model';
import { environment } from '../../environments/environment';
import { Customer } from '../models/customer.model'; // Updated import

@Injectable({
  providedIn: 'root'
})
export class ICustomerService { // Updated class name
  private apiUrl = `${environment.serverHostAddress}/api/Customer`; // Updated URL
  private refreshCustomersSubject = new Subject<void>(); // Updated Subject name
  
  constructor(private http: HttpClient) { }

  getCustomers(): Observable<Customer[]> { // Updated method
    return this.http.post<Customer[]>(this.apiUrl + "/getCustomers", {}); // Updated URL
  }

  getCustomer(id: number): Observable<Customer> { // Updated method
    return this.http.post<Customer>(this.apiUrl + "/getCustomer", id); // Updated URL
  }

  deleteCustomer(id: number): Observable<DbResult> { // Updated method
    return this.http.post<DbResult>(this.apiUrl + "/deleteCustomer", id); // Updated URL
  }

  createOrUpdateCustomer(customer: Customer): Observable<DbResult> { // Updated method
    customer.c_cre_date = new Date().toISOString(); // Updated property name
    return this.http.post<DbResult>(this.apiUrl + "/createOrUpdateCustomer", customer); // Updated URL
  }

  get refreshCustomers$() { // Updated property
    return this.refreshCustomersSubject.asObservable();
  }

  refreshCustomers(): void { // Updated method
    this.refreshCustomersSubject.next();
  }
}
