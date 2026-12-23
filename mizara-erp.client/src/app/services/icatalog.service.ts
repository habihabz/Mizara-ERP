import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { environment } from '../../environments/environment';
import { DbResult } from '../models/dbresult.model';
import { AttributeValue, Brand, Category, ProductDetail, ProductFilter, ProductRow, ShopImportResult, StockLedgerRow } from '../models/catalog.model';

/** Product master (CatalogController). Photos use the website image upload (IWebsiteService.uploadImage / imageUrl). */
@Injectable({
  providedIn: 'root'
})
export class ICatalogService {
  private apiUrl = `${environment.serverHostAddress}/api/Catalog`;

  constructor(private http: HttpClient) { }

  // Categories
  getCategories(activeOnly = false): Observable<Category[]> {
    return this.http.post<Category[]>(`${this.apiUrl}/getCategories`, { active_only: activeOnly ? 'Y' : 'N' });
  }
  saveCategory(item: any, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateCategory`, { item, user });
  }
  deleteCategory(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteCategory`, { id });
  }

  // Brands
  getBrands(activeOnly = false): Observable<Brand[]> {
    return this.http.post<Brand[]>(`${this.apiUrl}/getBrands`, { active_only: activeOnly ? 'Y' : 'N' });
  }
  saveBrand(item: any, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateBrand`, { item, user });
  }
  deleteBrand(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteBrand`, { id });
  }

  // Attributes
  getAttributes(activeOnly = false): Observable<any[]> {
    return this.http.post<any[]>(`${this.apiUrl}/getAttributes`, { active_only: activeOnly ? 'Y' : 'N' });
  }
  getAttributeValues(attribute = 0, activeOnly = false): Observable<AttributeValue[]> {
    return this.http.post<AttributeValue[]>(`${this.apiUrl}/getAttributeValues`, { attribute, active_only: activeOnly ? 'Y' : 'N' });
  }
  saveAttribute(item: any, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/createOrUpdateAttribute`, { item, user });
  }
  deleteAttribute(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteAttribute`, { id });
  }

  // Products
  getProducts(filter: ProductFilter): Observable<ProductRow[]> {
    return this.http.post<ProductRow[]>(`${this.apiUrl}/getProducts`, filter);
  }
  getProduct(id: number): Observable<ProductDetail> {
    return this.http.post<ProductDetail>(`${this.apiUrl}/getProduct`, { id });
  }
  saveProduct(item: any, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/saveProduct`, { item, user });
  }
  deleteProduct(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/deleteProduct`, { id });
  }

  // Products from Qbizo
  /** Adds Qbizo items (rows of the "webCatalog" report + chosen category) as products; real photos are looked up by barcode. */
  importFromQbizo(items: any[], options: { online_only_with_photo: boolean; featured: boolean; new_arrival: boolean }, user: number): Observable<ShopImportResult[]> {
    return this.http.post<ShopImportResult[]>(`${this.apiUrl}/importFromQbizo`, { items, ...options, user });
  }
  getQbizoLinkedItems(): Observable<number[]> {
    return this.http.post<number[]>(`${this.apiUrl}/getQbizoLinkedItems`, {});
  }
  /** Price, MRP and stock of the linked products from Qbizo now (also runs every 30 minutes). */
  syncFromQbizo(): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/syncFromQbizo`, {});
  }
  /** Looks up the product's real photo by its barcode and adds it to the product. */
  findProductPhoto(id: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/findProductPhoto`, { id });
  }

  // Stock
  adjustStock(variant: number, qty: number, type: string, remarks: string, user: number): Observable<DbResult> {
    return this.http.post<DbResult>(`${this.apiUrl}/adjustStock`, { variant, qty, type, remarks, user });
  }
  getStockLedger(variant: number): Observable<StockLedgerRow[]> {
    return this.http.post<StockLedgerRow[]>(`${this.apiUrl}/getStockLedger`, { id: variant });
  }
}
