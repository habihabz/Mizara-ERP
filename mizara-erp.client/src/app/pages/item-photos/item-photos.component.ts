import { Component, HostListener, OnInit, ElementRef, ViewChild } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { ColDef, RowClickedEvent } from 'ag-grid-community';
import { forkJoin } from 'rxjs';
import Swal from 'sweetalert2';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
import { IItemPhotoService, ItemPhoto, ItemPhotoCount, ShopPhoto } from '../../services/iitem-photo.service';
declare var $: any;

/**
 * Offline ERP > Product Photos: every Qbizo item with how many photos it has (photos are kept in the ERP, table ItemPhotos,
 * and added to the item's shop product too). Shows the items without a photo first; scan a barcode (USB scanner + Enter)
 * or click a row to open the item, take / choose several photos (aligned: right way up, centre square, 1200 px),
 * view them large, set the main one or delete. Same data as the staff app screen "Product Photos".
 */
@Component({
  selector: 'app-item-photos',
  templateUrl: './item-photos.component.html',
  styleUrls: ['./item-photos.component.css']
})
export class ItemPhotosComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  items: any[] = [];                    // Qbizo photoItems + photo counts
  private counts = new Map<number, ItemPhotoCount>();
  view: 'summary' | 'table' | 'gallery' = 'table';
  show: 'without' | 'with' | 'all' = 'without';
  category = '';
  /** Qbizo group: the shop keeps a group's items side by side, so photos are taken group by group. */
  group = '';
  groups: string[] = [];
  inStock = true;
  search = '';
  categories: string[] = [];
  rows: any[] = [];
  gallery: any[] = [];
  galleryLimit = 60;
  k = { items: 0, without: 0, with: 0, done: 0, photos: 0 };

  // modal
  open: any = null;
  photos: ItemPhoto[] = [];
  shopPhotos: ShopPhoto[] = [];
  photosLoading = false;
  uploading = 0;
  big: string | null = null;            // large view
  @ViewChild('fileInput') fileInput?: ElementRef<HTMLInputElement>;
  @ViewChild('cameraInput') cameraInput?: ElementRef<HTMLInputElement>;
  @ViewChild('searchBox') searchBox?: ElementRef<HTMLInputElement>;

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService, private snack: SnackBarService,
              public iphoto: IItemPhotoService, private host: ElementRef<HTMLElement>, private route: ActivatedRoute) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.qbizo.onChange(() => this.init());
    await this.init();
  }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.ready) this.load();
  }

  get ready(): boolean { return this.qbizo.available && this.qb.configured; }

  async load() {
    this.loading = true;
    this.error = '';
    const r = await this.qbizo.report('photoItems', {});
    if (!r.ok) { this.loading = false; this.error = r.message || 'Could not read the items from Qbizo'; return; }
    const list = r.sets?.[0] ?? [];
    this.iphoto.getCounts().subscribe(c => {
      this.counts = new Map((c || []).map(x => [Number(x.item), x] as [number, ItemPhotoCount]));
      this.items = list.map((i: any) => this.withCounts(i));
      this.categories = [...new Set(this.items.map(i => i.category as string))].sort();
      this.groups = [...new Set(this.items.map(i => (i.item_group || '') as string))].filter(g => g).sort();
      this.loading = false;
      this.apply();
      setTimeout(() => this.fitGrid(), 50);
      // opened from Items & Stock "Manage photos" with ?q=<code>: open that item
      const q = this.route.snapshot.queryParamMap.get('q');
      if (q && !this.open) { this.search = q; this.onEnter(); }
    }, e => { this.loading = false; this.error = 'Could not load the photo counts'; console.error(e); });
  }

  private withCounts(i: any) {
    const c = this.counts.get(Number(i.item_id));
    const photos = Number(c?.photos || 0), shop = Number(c?.shop_photos || 0);
    return { ...i, photos, shop_photos: shop, total_photos: Math.max(photos, shop), product: c?.product ?? null, main_file: c?.main_file ?? null };
  }

  /** Category changed: groups of that category; keep the group only when it is still there. */
  onCategory() {
    this.groups = [...new Set(this.items.filter(i => !this.category || i.category === this.category).map(i => (i.item_group || '') as string))]
      .filter(g => g).sort();
    if (this.group && !this.groups.includes(this.group)) this.group = '';
    this.apply();
  }

  apply() {
    const q = this.search.trim().toLowerCase();
    const base = this.items.filter(i => (!this.category || i.category === this.category) && (!this.group || i.item_group === this.group)
      && (!this.inStock || Number(i.stock) > 0))
      // group by group, as the items stand in the shop
      .sort((a, b) => String(a.item_group || '').localeCompare(String(b.item_group || '')) || String(a.item || '').localeCompare(String(b.item || '')));
    const withP = base.filter(i => i.total_photos > 0);
    this.k = { items: base.length, with: withP.length, without: base.length - withP.length,
      done: base.length ? Math.round(withP.length * 100 / base.length) : 0, photos: base.reduce((s, i) => s + i.photos, 0) };
    this.rows = base.filter(i => (this.show === 'all' || (this.show === 'with') === (i.total_photos > 0))
      && (!q || `${i.item} ${i.code} ${i.barcode || ''} ${i.brand} ${i.item_group}`.toLowerCase().includes(q)));
    this.gallery = withP.filter(i => !q || `${i.item} ${i.code} ${i.barcode || ''}`.toLowerCase().includes(q));
  }

  setView(v: 'summary' | 'table' | 'gallery') { this.view = v; if (v === 'table') setTimeout(() => this.fitGrid(), 30); }

  /** USB scanner / Enter: exact code or barcode opens the item; otherwise Qbizo item search (all barcodes of the item). */
  async onEnter() {
    const q = this.search.trim();
    if (!q) return;
    const lc = q.toLowerCase();
    let hit = this.items.find(i => String(i.code).toLowerCase() === lc || String(i.barcode || '').toLowerCase() === lc);
    if (!hit) {
      const r = await this.qbizo.report('itemSearch', { q, limit: 5 });
      const found = r.ok ? (r.sets?.[0] ?? []) : [];
      const exact = found.find((f: any) => Number(f.match_rank) === 0) || (found.length === 1 ? found[0] : null);
      if (exact) hit = this.items.find(i => Number(i.item_id) === Number(exact.item_id));
    }
    if (hit) { this.search = ''; this.apply(); this.openItem(hit); }
    else this.snack.showError(`No item with code or barcode "${q}"`);
  }

  openItem(i: any) {
    this.open = i;
    this.big = null;
    this.loadPhotos();
    $('#ipModal').modal('show');
  }

  private loadPhotos() {
    if (!this.open) return;
    this.photosLoading = true;
    this.iphoto.getPhotos(this.open.item_id).subscribe(s => {
      this.photos = s.photos || [];
      this.shopPhotos = s.shop || [];
      this.photosLoading = false;
      this.refreshCounts();
    }, e => { this.photosLoading = false; this.snack.showError('Could not load the photos'); console.error(e); });
  }

  /** After a change: the item's counts and main photo in the list, without reading Qbizo again. */
  private refreshCounts() {
    if (!this.open) return;
    const id = Number(this.open.item_id);
    const c: ItemPhotoCount = { item: id, photos: this.photos.length, shop_photos: this.shopPhotos.length + (this.open.product ? this.photos.length : 0),
      product: this.open.product, main_file: this.photos[0]?.ip_file ?? null };
    this.counts.set(id, c);
    const idx = this.items.findIndex(x => Number(x.item_id) === id);
    if (idx >= 0) { this.items[idx] = this.withCounts(this.items[idx]); this.open = this.items[idx]; }
    this.apply();
  }

  pick(camera = false) { (camera ? this.cameraInput : this.fileInput)?.nativeElement.click(); }

  async onFiles(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const files = Array.from(input.files || []);
    input.value = '';
    this.send(files, false);
  }

  /** Photo from a web address: open the brand's product page, right-click the photo → Copy image address, paste it here. */
  async fromLink() {
    if (!this.open) return;
    const x = await Swal.fire({
      title: 'Photo from a web link', input: 'url', inputPlaceholder: 'https://…/product.jpg',
      html: 'Open the product on the <b>brand\'s website</b> (or use <i>Search photo</i>), right-click the photo → <b>Copy image address</b>, and paste it here.',
      showCancelButton: true, confirmButtonText: 'Add photo',
    });
    const url = String(x.value || '').trim();
    if (!x.isConfirmed || !url) return;
    this.uploading = 1;
    let file: File;
    try { file = await this.iphoto.fetchImage(url); }
    catch (e) { this.uploading = 0; this.snack.showError(await this.iphoto.fetchError(e)); return; }
    this.send([file], true);
  }

  /** Aligns (camera photos: centre square; web photos: fitted on white) and uploads. */
  private async send(files: File[], fit: boolean) {
    if (!files.length || !this.open) return;
    const room = 12 - this.photos.length;
    if (room <= 0) { this.uploading = 0; this.snack.showError('This item already has 12 photos. Delete one first.'); return; }
    this.uploading = Math.min(files.length, room);
    const aligned = await Promise.all(files.slice(0, room).map(f => this.iphoto.align(f, 1200, fit)));
    this.iphoto.upload(this.open, aligned).subscribe(res => {
      this.uploading = 0;
      const ok = res.filter(r => r.id > 0).length, bad = res.filter(r => r.id <= 0);
      const shop = res.find(r => r.shop)?.shop;
      if (ok) this.snack.showSuccess(`${ok} photo${ok === 1 ? '' : 's'} added${shop ? ' · ' + shop : ''}`);
      if (bad.length) this.snack.showError(bad.map(b => b.message).join(' · '));
      this.loadPhotos();
    }, e => { this.uploading = 0; this.snack.showError(e?.error?.message || 'Could not upload the photos'); console.error(e); });
  }

  setMain(p: ItemPhoto) {
    this.iphoto.setMain(p.ip_id).subscribe(r => { if (r.id > 0) this.loadPhotos(); else this.snack.showError(r.message); });
  }

  /** Deletes a photo of the shop product (e.g. a customer's photo found online); the product is hidden while it has none. */
  removeShop(s: { pi_id: number; pi_file: string }) {
    const last = this.shopPhotos.length + this.photos.length <= 1;
    Swal.fire({ title: 'Delete this shop photo?', icon: 'warning',
      text: last ? 'It is the only photo: the product is hidden from the online shop until you add a new one.' : 'It is removed from the online shop product.',
      showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33' }).then(x => {
      if (!x.isConfirmed) return;
      this.iphoto.deleteShopPhoto(s.pi_id).subscribe(r => {
        if (r.id > 0) { this.snack.showSuccess('Photo deleted'); if (this.big === s.pi_file) this.big = null; this.loadPhotos(); }
        else this.snack.showError(r.message);
      }, () => this.snack.showError('Could not delete the photo'));
    });
  }

  remove(p: ItemPhoto) {
    Swal.fire({ title: 'Delete this photo?', text: this.open?.product ? 'It is removed from the online shop too.' : '', icon: 'warning',
      showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33' }).then(x => {
      if (!x.isConfirmed) return;
      this.iphoto.deletePhoto(p.ip_id).subscribe(r => {
        if (r.id > 0) { this.snack.showSuccess('Photo deleted'); if (this.big === p.ip_file) this.big = null; this.loadPhotos(); }
        else this.snack.showError(r.message);
      }, () => this.snack.showError('Could not delete the photo'));
    });
  }

  url(f: string | null | undefined) { return this.iphoto.imageUrl(f); }
  num(v: any) { const n = Number(v); return v == null || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  money(v: any) { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }

  // ───────── grid ─────────
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  cols: ColDef[] = [
    { headerName: '', colId: 'thumb', width: 64, sortable: false, filter: false,
      cellRenderer: (p: any) => p.data?.main_file ? `<img src="${this.url(p.data.main_file)}" class="ip-thumb" loading="lazy" alt="">`
        : `<span class="ip-nophoto"><i class="fa fa-camera"></i></span>` },
    { headerName: 'Item', field: 'item', minWidth: 220, flex: 2, cellStyle: { fontWeight: '600' } },
    { headerName: 'Code', field: 'code', width: 100 },
    { headerName: 'Barcode', field: 'barcode', width: 140 },
    { headerName: 'Category', field: 'category', width: 140 },
    { headerName: 'Group', field: 'item_group', width: 140 },
    { headerName: 'Brand', field: 'brand', width: 120 },
    { headerName: 'Stock', field: 'stock', width: 85, type: 'rightAligned', filter: 'agNumberColumnFilter', valueFormatter: p => this.num(p.value) },
    { headerName: 'Price', field: 'sell_price', width: 95, type: 'rightAligned', filter: 'agNumberColumnFilter', valueFormatter: p => this.money(p.value) },
    { headerName: 'Photos', field: 'total_photos', width: 90, type: 'rightAligned', filter: 'agNumberColumnFilter',
      cellRenderer: (p: any) => +p.value > 0 ? `<span class="badge badge-success">${p.value}</span>` : '<span class="badge badge-danger">none</span>',
      tooltipValueGetter: p => p.data ? `${p.data.photos} taken here · ${p.data.shop_photos} on the shop product` : '' },
    { headerName: 'Shop', colId: 'shop', width: 80, valueGetter: p => p.data?.product ? 'Yes' : '', headerTooltip: 'Item is a product of the online shop' },
  ];
  getRowStyle = (): any => ({ cursor: 'pointer' });
  onRow(e: RowClickedEvent) { this.openItem(e.data); }

  gridHeight = 520;
  @HostListener('window:resize') fitGrid() {
    const grid = this.host.nativeElement.querySelector<HTMLElement>('ag-grid-angular');
    if (!grid || grid.offsetParent === null) return;
    this.gridHeight = Math.max(360, Math.floor(window.innerHeight - grid.getBoundingClientRect().top - 28));
  }
}
