import { Injectable } from '@angular/core';
import { BehaviorSubject, Observable } from 'rxjs';
import { distinctUntilChanged, filter, map } from 'rxjs/operators';

export interface CurrentShop { s_id: number; s_name: string; }

/**
 * The shop the user is working in — chosen at login, used by every page (entries and reports).
 * Only admins (u_is_admin = 'Y') can switch it from the top bar; pages subscribe to `shopId$`
 * and reload when it changes.
 */
@Injectable({ providedIn: 'root' })
export class ShopContextService {
  private static readonly KEY = 'shop';
  private subject = new BehaviorSubject<CurrentShop | null>(ShopContextService.read());

  /** Current shop (null until one is chosen). */
  get shop(): CurrentShop | null { return this.subject.value; }
  get shopId(): number { return this.subject.value?.s_id || 0; }
  get shopName(): string { return this.subject.value?.s_name || ''; }

  /** Emits the current shop now and on every change (only once a shop is chosen). */
  get shop$(): Observable<CurrentShop> {
    return this.subject.pipe(filter((s): s is CurrentShop => !!s), distinctUntilChanged((a, b) => a.s_id === b.s_id));
  }
  get shopId$(): Observable<number> { return this.shop$.pipe(map(s => s.s_id)); }

  set(shop: CurrentShop, userId?: number): void {
    const s = { s_id: shop.s_id, s_name: shop.s_name };
    sessionStorage.setItem(ShopContextService.KEY, JSON.stringify(s));
    if (userId) localStorage.setItem(`mizara.lastShop.${userId}`, String(s.s_id));   // preselect next login
    this.subject.next(s);
  }

  clear(): void {
    sessionStorage.removeItem(ShopContextService.KEY);
    this.subject.next(null);
  }

  lastShopOf(userId: number): number { return +(localStorage.getItem(`mizara.lastShop.${userId}`) || 0); }

  /** Admins may switch the shop after login; other users work in the shop picked at login. */
  canSwitch(user: { u_is_admin?: string } | null | undefined): boolean { return user?.u_is_admin === 'Y'; }

  private static read(): CurrentShop | null {
    try { return JSON.parse(sessionStorage.getItem(ShopContextService.KEY) || 'null'); } catch { return null; }
  }
}
