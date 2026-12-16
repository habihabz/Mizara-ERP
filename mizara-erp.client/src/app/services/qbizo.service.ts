import { Injectable, NgZone } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';
import { environment } from '../../environments/environment';

/** Shape of window.mizaraDesktop (exposed by mizara-erp.desktop/src/preload.js). */
interface MizaraDesktop {
  isDesktop: boolean;
  platform: string;
  qbizo?: {
    status(): Promise<QbizoStatus | null>;
    report(name: string, params: any): Promise<QbizoResult>;
    openSettings(): Promise<void>;
    onChange(cb: () => void): void;
  };
}
export interface QbizoStatus { configured: boolean; server?: string; port?: number; database?: string; user?: string; }
export interface QbizoResult { ok: boolean; sets?: any[][]; code?: string; message?: string; }
/** Where Qbizo data comes from: the server (WireGuard tunnel to the shop), the desktop app on a shop PC, or nowhere. */
export type QbizoSource = 'server' | 'desktop' | 'none';

/**
 * Offline ERP (Qbizo) reports. Data comes from the server (`api/Qbizo`, which reads the shop's Qbizo SQL Server
 * over the WireGuard tunnel) when the server has a Qbizo connection; otherwise from the desktop app, which reads
 * it on the shop network. Both return the same { ok, sets, code, message } for the same named reports.
 */
@Injectable({ providedIn: 'root' })
export class QbizoService {
  private apiUrl = `${environment.serverHostAddress}/api/Qbizo`;
  private _source: QbizoSource = 'none';
  private _checked = false;

  constructor(private zone: NgZone, private http: HttpClient) { }

  private get bridge(): MizaraDesktop | undefined { return (window as any).mizaraDesktop; }
  get isDesktop(): boolean { return !!this.bridge?.isDesktop; }
  get source(): QbizoSource { return this._source; }
  /** status() has finished at least once (avoid flashing "not available" while checking). */
  get checked(): boolean { return this._checked; }
  /** Some source of Qbizo data exists (known after status()). */
  get available(): boolean { return this._source !== 'none'; }
  /** Connection settings are edited only in the desktop app; the server's are in its config. */
  get canEditSettings(): boolean { return this._source === 'desktop'; }

  /** Picks the source: server first, then the desktop bridge. */
  async status(): Promise<QbizoStatus> {
    try {
      const s = await firstValueFrom(this.http.post<QbizoStatus>(`${this.apiUrl}/getStatus`, {}));
      if (s?.configured) return this.done('server', s);
    } catch { /* server unreachable or no access: try the desktop app */ }
    if (this.bridge?.qbizo) return this.done('desktop', (await this.bridge.qbizo.status()) || { configured: false });
    return this.done('none', { configured: false });
  }

  private done(source: QbizoSource, s: QbizoStatus): QbizoStatus {
    this._source = source;
    this._checked = true;
    return s;
  }

  /** Runs a named report; resolves inside the Angular zone so the view updates. */
  report(name: string, params: any): Promise<QbizoResult> {
    if (this._source === 'server') {
      return firstValueFrom(this.http.post<QbizoResult>(`${this.apiUrl}/getReport`, { name, params }))
        .catch(e => ({ ok: false, code: e?.error?.code || 'ERROR', message: e?.error?.message || e?.message || 'Could not load the report' }));
    }
    if (this._source === 'desktop') {
      return this.bridge!.qbizo!.report(name, params).then(r => this.zone.run(() => r), e => this.zone.run(() => ({ ok: false, message: String(e?.message || e) })));
    }
    return Promise.resolve({ ok: false, code: 'NO_SOURCE', message: 'Qbizo is not connected. Ask the admin to set up the server connection, or use the desktop app on a shop PC.' });
  }

  openSettings(): void { if (this.canEditSettings) this.bridge?.qbizo?.openSettings(); }

  onChange(cb: () => void): void { this.bridge?.qbizo?.onChange(() => this.zone.run(cb)); }
}
