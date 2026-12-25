import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';

export interface ItemPhotoCount { item: number; photos: number; shop_photos: number; product: number | null; main_file: string | null; }
export interface ItemPhoto { ip_id: number; ip_item: number; ip_file: string; ip_sort: number; ip_cre_date: string; added_by: string | null; }
export interface ShopPhoto { pi_id: number; pi_file: string; pi_credit: string | null; product: number | null; }
export interface ItemPhotoSet { photos: ItemPhoto[]; shop: ShopPhoto[]; }
export interface ItemPhotoUploadResult { file_name: string; id: number; message: string; }

/** Product photos of Qbizo items (ItemPhotoController). Images are served by /api/Public/image/<file>. */
@Injectable({ providedIn: 'root' })
export class IItemPhotoService {
  private apiUrl = `${environment.serverHostAddress}/api/ItemPhoto`;

  constructor(private http: HttpClient) { }

  getCounts(): Observable<ItemPhotoCount[]> { return this.http.post<ItemPhotoCount[]>(`${this.apiUrl}/getItemPhotoCounts`, {}); }
  getPhotos(item: number): Observable<ItemPhotoSet> { return this.http.post<ItemPhotoSet>(`${this.apiUrl}/getItemPhotos`, { item }); }
  deletePhoto(id: number): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/deleteItemPhoto`, { id }); }
  setMain(id: number): Observable<DbResult> { return this.http.post<DbResult>(`${this.apiUrl}/setItemPhotoMain`, { id }); }

  upload(item: { item_id: number; code?: string; item?: string; barcode?: string }, files: File[]): Observable<ItemPhotoUploadResult[]> {
    const form = new FormData();
    form.append('item', String(item.item_id));
    form.append('code', item.code || '');
    form.append('name', item.item || '');
    form.append('barcode', item.barcode || '');
    for (const f of files) form.append('files', f, f.name);
    return this.http.post<ItemPhotoUploadResult[]>(`${this.apiUrl}/uploadItemPhotos`, form);
  }

  imageUrl(file: string | null | undefined): string {
    return file ? `${environment.serverHostAddress}/api/Public/image/${encodeURIComponent(file)}` : '';
  }

  /**
   * "Align" a product photo before upload: turn it the right way up (camera orientation), crop the centre square and
   * scale it to 1200 × 1200 JPEG, so every product photo has the same shape and size. Falls back to the original file.
   */
  async align(file: File, size = 1200): Promise<File> {
    try {
      const bmp = await createImageBitmap(file, { imageOrientation: 'from-image' } as any);
      const side = Math.min(bmp.width, bmp.height);
      const out = Math.min(size, side);
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = out;
      const ctx = canvas.getContext('2d')!;
      ctx.fillStyle = '#fff';
      ctx.fillRect(0, 0, out, out);
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(bmp, (bmp.width - side) / 2, (bmp.height - side) / 2, side, side, 0, 0, out, out);
      bmp.close();
      const blob: Blob | null = await new Promise(res => canvas.toBlob(b => res(b), 'image/jpeg', 0.88));
      if (!blob) return file;
      const name = (file.name.replace(/\.[^.]+$/, '') || 'photo') + '.jpg';
      return new File([blob], name, { type: 'image/jpeg' });
    } catch {
      return file;
    }
  }
}
