import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';

export interface WhatsAppInvite {
  wi_id: number; wi_phone: string; wi_name?: string; wi_source?: string; wi_status?: string;
  wi_invite_count: number; wi_last_invited?: string; wi_upd_by_name?: string;
}

/** Who has been invited to the Mizara WhatsApp community (api/WhatsAppInvite). */
@Injectable({ providedIn: 'root' })
export class WhatsAppInviteService {
  private apiUrl = `${environment.serverHostAddress}/api/WhatsAppInvite`;

  constructor(private http: HttpClient) { }

  getWhatsAppInvites(): Observable<WhatsAppInvite[]> {
    return this.http.post<WhatsAppInvite[]>(`${this.apiUrl}/getWhatsAppInvites`, {});
  }

  /** status 'Invited' adds one to the invite count; 'Joined' / 'Declined' only change the status. */
  createOrUpdateWhatsAppInvite(wi_phone: string, wi_name: string | null, wi_status: string, wi_user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateWhatsAppInvite`, { wi_phone, wi_name, wi_status, wi_user });
  }

  deleteWhatsAppInvite(wi_phone: string): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteWhatsAppInvite`, { wi_phone });
  }

  /** Indian mobile → WhatsApp number with country code (919876543210). null if it does not look like a phone number. */
  static toWhatsApp(phone: string | null | undefined): string | null {
    const d = String(phone || '').replace(/\D/g, '');
    if (d.length === 10) return '91' + d;
    if (d.length === 11 && d.startsWith('0')) return '91' + d.slice(1);
    if (d.length === 12 && d.startsWith('91')) return d;
    if (d.length > 10 && d.length <= 15) return d;
    return null;
  }
}
