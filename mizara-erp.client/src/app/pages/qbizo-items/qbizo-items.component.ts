import { Component, ElementRef, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { CellClickedEvent, ColDef } from 'ag-grid-community';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
import { IItemPhotoService } from '../../services/iitem-photo.service';
import { firstValueFrom } from 'rxjs';

/**
 * Offline ERP > Items & Stock: find a shop item (Qbizo) by code, name, description, alias, HSN or barcode
 * (a USB barcode scanner types into the search box and presses Enter), then see everything about it:
 * stock, prices, suppliers compared with the suggested one, purchase history, batches, codes, sales, movements.
 * Same Qbizo reports as the mobile app: itemSearch {q, limit} and itemDetail {id} (9 result sets).
 */
@Component({
  selector: 'app-qbizo-items',
  templateUrl: './qbizo-items.component.html',
  styleUrls: ['./qbizo-items.component.css']
})
export class QbizoItemsComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  error = '';

  q = '';
  searching = false;
  searched = '';
  results: any[] = [];
  private gen = 0;
  private timer: any;

  loadingDetail = false;
  item: any = null;
  warehouses: any[] = [];
  batches: any[] = [];
  prices: any[] = [];
  codes: string[] = [];
  monthly: any[] = [];
  moves: any[] = [];
  suppliers: any[] = [];
  purchases: any[] = [];
  advice: SupplierAdvice | null = null;

  @ViewChild('searchBox') searchBox?: ElementRef<HTMLInputElement>;
  @ViewChild('detailTop') detailTop?: ElementRef<HTMLElement>;

  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  cols: ColDef[] = [
    { headerName: 'Code', field: 'code', width: 110, pinned: 'left' },
    { headerName: 'Item', field: 'item', minWidth: 220, flex: 2, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Description', field: 'description', minWidth: 160, flex: 1 },
    { headerName: 'Category', field: 'category', width: 140 },
    { headerName: 'Group', field: 'item_group', width: 140 },
    { headerName: 'Price', field: 'sell_price', width: 95, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Cost', field: 'purchase_price', width: 95, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    {
      headerName: 'Stock', field: 'stock', width: 100, type: 'rightAligned',
      valueFormatter: p => this.qty(p.value) + (p.data?.unit ? ' ' + p.data.unit : ''),
      cellStyle: p => ({ fontWeight: 'bold', color: this.stockColor(p.data) }),
    },
    { headerName: 'Last sold', field: 'last_sale', width: 115, valueFormatter: p => this.date(p.value) },
  ];

  /** Product photos of the open item (own ItemPhotos first, then shop images); viewer index or -1. */
  photos: string[] = [];
  photoView = -1;
  photoBusy = '';
  private photoGen = 0;

  constructor(iuserService: IuserService, private router: Router, private route: ActivatedRoute, public qbizo: QbizoService,
    public iphoto: IItemPhotoService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.qbizo.onChange(() => this.init());
    await this.init();
  }

  ngOnDestroy() { clearTimeout(this.timer); }

  private async init() {
    this.qb = await this.qbizo.status();
    // opened from another page with ?q=<code> (e.g. Reorder by Supplier): search it and open an exact match
    const q = this.route.snapshot.queryParamMap.get('q');
    if (q && this.ready) { this.q = q; this.search(true); }
    setTimeout(() => this.searchBox?.nativeElement.focus(), 0);
  }

  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  /** Search while typing (from 2 characters, 400 ms after the last key). */
  onType() {
    clearTimeout(this.timer);
    if (this.q.trim().length < 2) return;
    this.timer = setTimeout(() => this.search(false), 400);
  }

  /** Enter (or a barcode scanner): search now; a single exact code / barcode match opens at once. */
  async search(openExact = true) {
    clearTimeout(this.timer);
    const q = this.q.trim();
    if (q.length < 1) return;
    const gen = ++this.gen;
    this.searching = true;
    this.error = '';
    const r = await this.qbizo.report('itemSearch', { q, limit: 100 });
    if (gen !== this.gen) return;
    this.searching = false;
    this.searched = q;
    if (!r.ok) { this.error = r.message || 'Search failed'; this.results = []; return; }
    this.results = r.sets?.[0] ?? [];
    const exact = this.results.filter(x => Number(x.match_rank) === 0);
    if (openExact && exact.length === 1) this.open(exact[0].item_id);
    else if (this.results.length === 1) this.open(this.results[0].item_id);
  }

  clear() {
    this.q = '';
    this.results = [];
    this.searched = '';
    this.item = null;
    this.searchBox?.nativeElement.focus();
  }

  onRowClicked(e: CellClickedEvent) { if (e.data?.item_id) this.open(e.data.item_id); }

  async open(id: number) {
    this.loadingDetail = true;
    this.error = '';
    const r = await this.qbizo.report('itemDetail', { id });
    this.loadingDetail = false;
    if (!r.ok) { this.error = r.message || 'Could not load the item'; return; }
    const s = r.sets ?? [];
    const set = (i: number) => s[i] ?? [];
    this.item = set(0)[0] ?? null;
    this.warehouses = set(1);
    this.batches = set(2);
    this.prices = set(3);
    this.monthly = set(5);
    this.moves = set(6);
    this.suppliers = [...set(7)].sort((a, b) => Number(a.price_rank) - Number(b.price_rank));
    this.purchases = set(8);
    this.advice = supplierAdvice(this.suppliers);
    const batchCodes = this.batches.flatMap(b => [b.ean, b.system_barcode]);
    this.codes = [...new Set([...set(4).map(b => b.barcode), ...batchCodes].filter(c => c != null && String(c).trim() !== '').map(String))];
    this.loadPhotos(id);
    setTimeout(() => this.detailTop?.nativeElement.scrollIntoView({ behavior: 'smooth', block: 'start' }), 50);
  }

  async loadPhotos(id: number) {
    const gen = ++this.photoGen;
    this.photos = [];
    try {
      const r = await firstValueFrom(this.iphoto.getPhotos(id));
      if (gen !== this.photoGen) return;
      this.photos = [...(r.photos ?? []).map(x => x.ip_file), ...(r.shop ?? []).map(x => x.pi_file)].filter(f => !!f);
    } catch { /* photos are optional */ }
  }

  /** Take / choose photos for the open item: aligned (upright, centre square, 1200 px) and added. */
  async addPhotos(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const files = Array.from(input.files ?? []);
    input.value = '';
    const it = this.item;
    if (!it || !files.length) return;
    this.photoBusy = 'Adding ' + files.length + ' photo' + (files.length > 1 ? 's' : '') + '…';
    try {
      const aligned = await Promise.all(files.map(f => this.iphoto.align(f)));
      const res = await firstValueFrom(this.iphoto.upload({ item_id: it.item_id, code: it.code, item: it.item, barcode: this.codes[0] }, aligned));
      const bad = (res ?? []).filter(x => !(x.id > 0)).map(x => x.message);
      if (bad.length) alert(bad.join('\n'));
    } catch {
      alert('Could not upload the photos. Check the connection and try again.');
    }
    this.photoBusy = '';
    this.loadPhotos(it.item_id);
  }

  showPhoto(n: number) { this.photoView = (n + this.photos.length) % this.photos.length; }

  closeDetail() { this.item = null; this.photos = []; this.photoView = -1; }

  // ── display helpers ──
  get unit(): string { return this.item?.unit ? String(this.item.unit) : ''; }
  get per(): string { return this.unit ? ' / ' + this.unit : ''; }
  get flags(): string[] {
    const it = this.item; if (!it) return [];
    return [Number(it.is_active) === 0 ? 'Inactive' : '', Number(it.disabled) === 1 ? 'Disabled' : '', Number(it.hide_in_pos) === 1 ? 'Hidden at the till' : ''].filter(x => x);
  }
  get showWarehouses(): boolean { return this.warehouses.length > 1 || (this.warehouses.length === 1 && this.warehouses[0].warehouse !== 'Primary'); }
  get showBatches(): boolean { return this.batches.length > 1 || this.batches.some(b => b.expiry || b.batch_no); }
  get monthlySaving(): number { return this.advice ? this.advice.savingPerUnit * Number(this.item?.sold30 || 0) : 0; }

  stockColor(it: any): string {
    const s = Number(it?.stock || 0), lvl = Number(it?.reorder_level || 0);
    return s <= 0 ? '#dc3545' : (lvl > 0 && s <= lvl ? '#c27c0e' : '#1a8a46');
  }
  moveType(t: string): string { return String(t || '').replace(/([a-z])([A-Z])/g, '$1 $2'); }

  money(v: any, dp = 2): string {
    const n = Number(v);
    return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: dp, maximumFractionDigits: dp });
  }
  qty(v: any): string { const n = Number(v); return v == null || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 3 }); }
  date(d: string) { if (!d) return ''; const x = new Date(String(d).substring(0, 10) + 'T00:00:00'); return isNaN(x.getTime()) ? d : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  dateTime(d: string) { if (!d) return ''; const x = new Date(String(d).replace(' ', 'T')); return isNaN(x.getTime()) ? d : this.date(d) + ' ' + x.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); }
  month(m: string) { const x = new Date(m + '-01T00:00:00'); return isNaN(x.getTime()) ? m : x.toLocaleDateString('en-GB', { month: 'short', year: 'numeric' }); }
  ago(d: string): string {
    if (!d) return 'Never';
    const x = new Date(String(d).substring(0, 10) + 'T00:00:00');
    const days = Math.floor((Date.now() - x.getTime()) / 86400000);
    return days <= 0 ? 'Today' : days === 1 ? 'Yesterday' : `${days} days ago`;
  }
  tel(p: string) { return 'tel:' + String(p).replace(/[^0-9+]/g, ''); }
}

/** Suggested supplier from the itemDetail suppliers set (8): lowest price on each supplier's latest bill (server-ranked). */
export interface SupplierAdvice { best: any; latest: any | null; sameAsBest: string[]; savingPerUnit: number; savingPct: number; }

export function supplierAdvice(suppliers: any[]): SupplierAdvice | null {
  if (!suppliers || suppliers.length < 2) return null;
  const sorted = [...suppliers].sort((a, b) => Number(a.price_rank) - Number(b.price_rank));
  const best = sorted[0];
  const bestRate = Number(best.last_rate);
  const latest = sorted.find(s => Number(s.latest) === 1) ?? null;
  const sameAsBest = sorted.slice(1).filter(s => Number(s.last_rate) === bestRate).map(s => String(s.supplier));
  const diff = latest ? Number(latest.last_rate) - bestRate : 0;
  const savingPerUnit = diff > 0 ? diff : 0;
  const savingPct = latest && Number(latest.last_rate) > 0 ? savingPerUnit * 100 / Number(latest.last_rate) : 0;
  return { best, latest, sameAsBest, savingPerUnit, savingPct };
}
