import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';

/** A staff-app screen and whether the role has it (getMobileRoleMenus). */
export interface MobileRoleMenu {
  mm_id: number;
  mm_key: string;
  mm_name: string;
  mm_description: string;
  mm_icon: string;
  mm_active_yn: string;
  allocated_yn: string;
  sort: number;
  home_yn: string;
}

/** Masters > Mobile Menu Allocation (api/MobileMenu). */
@Injectable({ providedIn: 'root' })
export class IMobileMenuService {
  private apiUrl = `${environment.serverHostAddress}/api/MobileMenu`;
  constructor(private http: HttpClient) { }

  getMobileRoleMenus(role: number): Observable<MobileRoleMenu[]> {
    return this.http.post<MobileRoleMenu[]>(this.apiUrl + '/getMobileRoleMenus', role);
  }

  saveMobileRoleMenus(role: number, menus: { mm_id: number; sort: number; home_yn: string }[], user: number): Observable<DbResult> {
    return this.http.post<DbResult>(this.apiUrl + '/saveMobileRoleMenus', { role, menus, user });
  }
}
