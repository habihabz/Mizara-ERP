import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { WebCollection, WebEnquiry, WebImageResult, WebImportResult, WebProduct, WebSetting, WebSlide } from '../models/website.model';

/** Shop website content (WebsiteController). Images are served publicly by /api/Public/image/<name>. */
@Injectable({
  providedIn: 'root'
})
export class IWebsiteService {
  private apiUrl = `${environment.serverHostAddress}/api/Website`;

  constructor(private http: HttpClient) { }

  imageUrl(fileName: string | null | undefined): string {
    return fileName ? `${environment.serverHostAddress}/api/Public/image/${encodeURIComponent(fileName)}` : '';
  }

  uploadImage(file: File): Observable<WebImageResult> {
    const form = new FormData();
    form.append('file', file, file.name);
    return this.http.post<WebImageResult>(`${this.apiUrl}/uploadWebImage`, form);
  }

  // Settings
  getSettings(): Observable<WebSetting[]> {
    return this.http.post<WebSetting[]>(`${this.apiUrl}/getWebSettings`, {});
  }
  saveSettings(settings: WebSetting[], user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/saveWebSettings`, { settings, user });
  }

  // Slides
  getSlides(): Observable<WebSlide[]> {
    return this.http.post<WebSlide[]>(`${this.apiUrl}/getWebSlides`, {});
  }
  saveSlide(item: WebSlide, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateWebSlide`, { item, user });
  }
  deleteSlide(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteWebSlide`, { id });
  }

  // Collections
  getCollections(): Observable<WebCollection[]> {
    return this.http.post<WebCollection[]>(`${this.apiUrl}/getWebCollections`, {});
  }
  saveCollection(item: WebCollection, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateWebCollection`, { item, user });
  }
  deleteCollection(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteWebCollection`, { id });
  }

  // Products
  getProducts(collection: number = 0): Observable<WebProduct[]> {
    return this.http.post<WebProduct[]>(`${this.apiUrl}/getWebProducts`, { collection, active_only: 'N' });
  }
  saveProduct(item: WebProduct, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateWebProduct`, { item, user });
  }
  /** Copies selling price, MRP and stock from Qbizo to every product linked to a Qbizo item. */
  syncProductsFromQbizo(): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/syncWebProductsFromQbizo`, {});
  }
  /** Adds Qbizo items (webCatalog rows + collection) as website products; branded items with a barcode get their real photo when found. */
  importProductsFromQbizo(items: any[], featured: boolean, user: number): Observable<WebImportResult[]> {
    return this.http.post<WebImportResult[]>(`${this.apiUrl}/importWebProductsFromQbizo`, { items, featured, user });
  }
  /** Looks up the product's real photo by its barcode in the open product databases. */
  findProductPhoto(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/findWebProductPhoto`, { id });
  }
  deleteProduct(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteWebProduct`, { id });
  }

  // Enquiries
  getEnquiries(status: string, from_date: string | null, to_date: string | null): Observable<WebEnquiry[]> {
    return this.http.post<WebEnquiry[]>(`${this.apiUrl}/getWebEnquiries`, { status, from_date: from_date || null, to_date: to_date || null });
  }
  updateEnquiry(id: number, status: string, notes: string, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/updateWebEnquiry`, { id, status, notes, user });
  }
  deleteEnquiry(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteWebEnquiry`, { id });
  }
}
