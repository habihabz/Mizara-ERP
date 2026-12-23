import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { WebCollection, WebColor, WebImportResult, WebProduct } from '../../models/website.model';
import { QbizoService } from '../../services/qbizo.service';
import { IuserService } from '../../services/iuser.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IWebsiteService } from '../../services/iwebsite.service';
declare var $: any;

/** Website > Website Products: items shown on the shop website (collections page + featured on home). */
@Component({
  selector: 'app-website-products',
  templateUrl: './website-products.component.html',
  styleUrls: ['./website-products.component.css']
})
export class WebsiteProductsComponent implements OnInit {
  pageLink = 'website-products';
  currentUser: User = new User();

  collections: WebCollection[] = [];
  products: WebProduct[] = [];
  filterCollection = 0;
  product: WebProduct = new WebProduct();
  badges = ['New', 'Bestseller', 'Offer', 'Limited', 'Bridal'];

  /** Colour options of the product being edited (saved as JSON in wp_colors). */
  colors: WebColor[] = [];
  readonly colorPresets: { name: string; hex: string }[] = [
    { name: 'Gold', hex: '#C9A227' }, { name: 'Rose Gold', hex: '#B76E79' }, { name: 'Silver', hex: '#BFC1C2' },
    { name: 'Black', hex: '#222222' }, { name: 'White', hex: '#F5F5F5' }, { name: 'Red', hex: '#C62828' },
    { name: 'Maroon', hex: '#7B1E2B' }, { name: 'Pink', hex: '#E86A92' }, { name: 'Peach', hex: '#F4A988' },
    { name: 'Nude', hex: '#D8A88A' }, { name: 'Green', hex: '#2E7D32' }, { name: 'Blue', hex: '#1E4FA3' },
    { name: 'Purple', hex: '#6A3D9A' }, { name: 'Brown', hex: '#6D4C41' }
  ];

  /** Qbizo item link (price, MRP and stock come from the shop system). */
  qbizoReady = false;
  qText = '';
  qResults: any[] = [];
  qSearching = false;
  qError = '';
  qLinked = '';          // "CODE · NAME" of the linked item, when known
  syncing = false;
  findingPhoto = false;
  private originalImage: string | null = null;
  get originalImageName(): string | null { return this.originalImage; }

  /** Add from Qbizo: items in stock (report webCatalog) to pick from. */
  impAll: any[] = [];
  impView: any[] = [];          // filtered rows shown (plain field: no new array per change detection)
  impLoading = false;
  impError = '';
  impText = '';
  impBranded = true;
  impBarcode = false;
  impCategory = '';
  impCategories: string[] = [];
  impFeatured = false;
  impSaving = false;
  impResults: WebImportResult[] = [];
  impSelected = 0;
  impMatches = 0;

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('productGrid') productGrid!: AgGridAngular;
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true, resizable: true };

  colDefs: ColDef[] = [
    {
      headerName: '', field: 'wp_image', width: 70, sortable: false, filter: false,
      cellRenderer: (p: any) => p.value
        ? `<img src="${this.iweb.imageUrl(p.value)}" style="width:44px;height:44px;object-fit:cover;border-radius:4px;margin-top:3px">`
        : `<span style="color:#bbb"><i class="fa fa-picture-o"></i></span>`
    },
    { headerName: 'Product', field: 'wp_name', flex: 1, minWidth: 180, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Collection', field: 'wp_collection_name', width: 170 },
    { headerName: 'Price', field: 'wp_price', width: 110, cellStyle: { textAlign: 'right' },
      valueFormatter: p => p.value == null ? 'Ask' : Number(p.value).toFixed(2) },
    { headerName: 'Stock', field: 'wp_stock', width: 90, cellStyle: { textAlign: 'right' },
      valueFormatter: p => p.value == null ? '' : String(p.value) },
    {
      headerName: 'Colours', field: 'wp_colors', width: 120, sortable: false, filter: false,
      cellRenderer: (p: any) => this.parseColors(p.value).map(c =>
        `<span title="${this.escape(c.name)}" style="display:inline-block;width:14px;height:14px;border-radius:50%;margin:0 2px;vertical-align:middle;border:1px solid #ccc;background:${this.safeHex(c.hex)}"></span>`).join('')
    },
    { headerName: 'Brand', field: 'wp_brand', width: 110 },
    { headerName: 'Qbizo', field: 'wp_qbizo_item', width: 90, valueFormatter: p => p.value ? '✓ Linked' : '' },
    { headerName: 'Badge', field: 'wp_badge', width: 100 },
    { headerName: 'Home page', field: 'wp_featured_yn', width: 110, valueFormatter: p => p.value === 'Y' ? '★ Featured' : '' },
    { headerName: 'Order', field: 'wp_sort', width: 80 },
    { headerName: 'Status', field: 'wp_active_yn', width: 90, valueFormatter: p => p.value === 'Y' ? 'Active' : 'Hidden' },
    {
      headerName: 'Edit', width: 95, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-edit', onEdit: (d: any) => this.edit(d) }
    },
    {
      headerName: 'Delete', width: 105, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: (d: any) => this.remove(d) }
    },
  ];

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    public iweb: IWebsiteService,
    private qbizo: QbizoService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.iweb.getCollections().subscribe(d => this.collections = d, e => this.log('getWebCollections', e));
    this.load();
    this.qbizo.status().then(s => this.qbizoReady = !!s?.configured || this.qbizo.available).catch(() => this.qbizoReady = false);
  }

  load() {
    this.iweb.getProducts(+this.filterCollection || 0).subscribe(d => this.products = d, e => this.log('getWebProducts', e));
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.productGrid?.api?.sizeColumnsToFit(), 100);
  }

  add() {
    this.product = Object.assign(new WebProduct(), {
      wp_collection: +this.filterCollection || (this.collections[0]?.wc_id ?? null),
      wp_sort: (this.products.length + 1) * 10
    });
    this.openModal();
  }

  edit(p: WebProduct) {
    this.product = { ...p };
    this.openModal();
  }

  private openModal() {
    this.originalImage = this.product.wp_image ?? null;
    this.colors = this.parseColors(this.product.wp_colors);
    this.qText = '';
    this.qResults = [];
    this.qError = '';
    this.qLinked = this.product.wp_qbizo_item ? `Qbizo item #${this.product.wp_qbizo_item}` : '';
    $('#productModal').modal('show');
  }

  // ─── Colours ───────────────────────────────────────────
  parseColors(json: string | null | undefined): WebColor[] {
    if (!json) return [];
    try {
      const list = JSON.parse(json);
      return Array.isArray(list) ? list.filter(c => c && c.name).map(c => ({ name: String(c.name), hex: this.safeHex(c.hex), image: c.image || null })) : [];
    } catch { return []; }
  }

  safeHex(hex: any): string { return /^#[0-9a-fA-F]{6}$/.test(String(hex || '')) ? String(hex) : '#CCCCCC'; }

  private escape(s: string): string {
    return String(s).replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as any)[ch]);
  }

  addColor(preset?: { name: string; hex: string }) {
    if (preset && this.colors.some(c => c.name.toLowerCase() === preset.name.toLowerCase())) return;
    this.colors.push({ name: preset?.name ?? '', hex: preset?.hex ?? '#C9A227', image: null });
  }

  removeColor(i: number) { this.colors.splice(i, 1); }

  moveColor(i: number, d: number) {
    const j = i + d;
    if (j < 0 || j >= this.colors.length) return;
    [this.colors[i], this.colors[j]] = [this.colors[j], this.colors[i]];
  }

  // ─── Qbizo link ────────────────────────────────────────
  async searchQbizo() {
    const q = this.qText.trim();
    if (!q) return;
    this.qSearching = true;
    this.qError = '';
    const r = await this.qbizo.report('itemSearch', { q, limit: 20 });
    this.qSearching = false;
    if (!r.ok) { this.qError = r.message || 'Search failed'; this.qResults = []; return; }
    this.qResults = r.sets?.[0] ?? [];
    if (!this.qResults.length) this.qError = 'No Qbizo item found';
  }

  /** Links the Qbizo item and copies its selling price, MRP (as old price when higher) and stock. */
  linkQbizo(r: any) {
    const p = this.product;
    const price = r.sell_price != null ? Number(r.sell_price) : null;
    const mrp = r.mrp != null ? Number(r.mrp) : null;
    p.wp_qbizo_item = Number(r.item_id);
    if (price != null && price > 0) {
      p.wp_price = price;
      p.wp_old_price = mrp != null && mrp > price ? mrp : null;
    }
    p.wp_stock = Math.max(0, Math.floor(Number(r.stock) || 0));
    if (!p.wp_name?.trim()) p.wp_name = this.titleCase(r.item || '');
    this.qLinked = `${r.code ?? ''} · ${r.item ?? ''}`;
    this.qResults = [];
    this.qText = '';
  }

  unlinkQbizo() {
    this.product.wp_qbizo_item = null;
    this.qLinked = '';
  }

  private titleCase(s: string): string {
    return s.toLowerCase().replace(/\s+/g, ' ').trim().replace(/\b([a-z])/g, m => m.toUpperCase());
  }

  /** Real photo by barcode for the product being edited (saved product only). */
  findPhoto() {
    const id = this.product.wp_id;
    if (!id) { this.snackBarService.showError('Save the product first'); return; }
    this.findingPhoto = true;
    this.iweb.findProductPhoto(id).subscribe(
      r => {
        this.findingPhoto = false;
        if (r.id > 0) {
          this.snackBarService.showSuccess(r.message);
          this.iweb.getProducts(0).subscribe(list => {
            this.products = list;
            const p = list.find(x => x.wp_id === id);
            if (p) { this.product.wp_image = p.wp_image; this.product.wp_image_credit = p.wp_image_credit; this.originalImage = p.wp_image; }
          });
        } else {
          this.snackBarService.showError(r.message);
        }
      },
      e => { this.findingPhoto = false; this.log('findWebProductPhoto', e); }
    );
  }

  // ─── Add from Qbizo ─────────────────────────────────────
  async openImport() {
    this.impResults = [];
    $('#importModal').modal('show');
    if (this.impAll.length) { this.markLinked(); this.filterImport(); return; }
    this.impLoading = true;
    this.impError = '';
    if (!this.qbizoReady) await this.qbizo.status().then(s => this.qbizoReady = !!s?.configured || this.qbizo.available).catch(() => { });
    const r = await this.qbizo.report('webCatalog', {});
    this.impLoading = false;
    if (!r.ok) { this.impError = r.message || 'Could not load Qbizo items'; return; }
    this.impAll = (r.sets?.[0] ?? []).map((x: any) => ({ ...x, sel: false, collection: this.guessCollection(x) }));
    this.impCategories = Array.from(new Set(this.impAll.map(x => x.category || 'Other'))).sort();
    this.markLinked();
    this.filterImport();
  }

  private markLinked() {
    const linked = new Set(this.products.map(p => Number(p.wp_qbizo_item)).filter(Boolean));
    this.impAll.forEach(x => { x.linked = linked.has(Number(x.item_id)); if (x.linked) x.sel = false; });
  }

  /** Website collection for a Qbizo category (by words in its name); changeable per row. */
  guessCollection(x: any): number | null {
    const c = String(x.category || '').toUpperCase(), g = String(x.item_group || '').toUpperCase();
    const bySlug = (slug: string) => this.collections.find(k => k.wc_slug === slug)?.wc_id ?? null;
    let slug = 'gifts';
    if (/GOLD COVERING|BRIDAL/.test(c) || /BANGLE|NECKLACE SET|HARAM/.test(g)) slug = 'bridal-sets';
    else if (/JWELLERY|JEWELLERY|JEWELRY|PEARL/.test(c)) slug = 'fashion-jewellery';
    else if (/PERFUME|ATTAR|ATHAR/.test(c + ' ' + g)) slug = 'perfumes';
    else if (/SKIN|HAIR CARE|HYGIENE|PERSONAL|BATH/.test(c)) slug = 'skin-care';
    else if (/COSMETIC|MAKEUP|NAIL|EYE|LIP/.test(c)) slug = 'makeup';
    return bySlug(slug) ?? this.collections[0]?.wc_id ?? null;
  }

  filterImport() {
    const words = this.impText.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const rows = this.impAll.filter(x =>
      (!this.impBranded || x.brand) && (!this.impBarcode || x.ean) &&
      (!this.impCategory || (x.category || 'Other') === this.impCategory) &&
      words.every(w => `${x.item} ${x.code} ${x.brand ?? ''} ${x.ean ?? ''} ${x.item_group ?? ''}`.toLowerCase().includes(w)));
    this.impMatches = rows.length;
    this.impView = rows.slice(0, 300);
    this.countSelected();
  }

  countSelected() { this.impSelected = this.impAll.filter(x => x.sel).length; }

  selectShown(on: boolean) {
    this.impView.forEach(x => { if (!x.linked) x.sel = on; });
    this.countSelected();
  }

  importSelected() {
    const items = this.impAll.filter(x => x.sel && !x.linked).map(x => ({
      item_id: Number(x.item_id), name: x.item, brand: x.brand, ean: x.ean, sell_price: x.sell_price, mrp: x.mrp,
      stock: x.stock, collection: Number(x.collection)
    }));
    if (!items.length) { this.snackBarService.showError('Tick the items to add'); return; }
    if (items.some(i => !i.collection)) { this.snackBarService.showError('Choose a collection for every ticked item'); return; }
    if (items.length > 200) { this.snackBarService.showError('Add up to 200 items at a time'); return; }
    this.impSaving = true;
    this.iweb.importProductsFromQbizo(items, this.impFeatured, this.currentUser.u_id).subscribe(
      res => {
        this.impSaving = false;
        this.impResults = res;
        const ok = res.filter(r => r.id > 0).length, withPhoto = res.filter(r => r.photo).length;
        this.snackBarService.showSuccess(`${ok} product(s) added, ${withPhoto} with a real photo`);
        this.load();
        this.iweb.getProducts(0).subscribe(list => { this.products = list; this.markLinked(); this.filterImport(); });
      },
      e => { this.impSaving = false; this.log('importWebProductsFromQbizo', e); }
    );
  }

  get impAdded(): number { return this.impResults.filter(r => r.id > 0).length; }
  get impWithPhoto(): number { return this.impResults.filter(r => r.photo).length; }

  syncAll() {
    this.syncing = true;
    this.iweb.syncProductsFromQbizo().subscribe(
      r => {
        this.syncing = false;
        if (r.id > 0) { this.snackBarService.showSuccess(r.message); this.load(); } else { this.snackBarService.showError(r.message); }
      },
      e => { this.syncing = false; this.log('syncWebProductsFromQbizo', e); }
    );
  }

  save() {
    const p = this.product;
    if (!p.wp_name?.trim()) { this.snackBarService.showError('Please enter the product name'); return; }
    if (!p.wp_collection) { this.snackBarService.showError('Please choose a collection'); return; }
    const colors = this.colors.map(c => ({ name: (c.name || '').trim(), hex: this.safeHex(c.hex), image: c.image || null })).filter(c => c.name);
    // empty number inputs arrive as '' or null: send null ("Ask for price")
    const num = (v: any) => (v === '' || v === null || v === undefined) ? null : Number(v);
    const stock = num(p.wp_stock);
    const item = {
      ...p, wp_price: num(p.wp_price), wp_old_price: num(p.wp_old_price), wp_collection: +p.wp_collection,
      wp_stock: stock == null ? null : Math.max(0, Math.floor(stock)),
      wp_colors: colors.length ? JSON.stringify(colors) : null,
      wp_qbizo_item: p.wp_qbizo_item || null,
      // own photo uploaded instead of the found one: drop the credit
      wp_image_credit: (p.wp_image ?? null) === this.originalImage ? p.wp_image_credit : null
    };
    this.iweb.saveProduct(item, this.currentUser.u_id).subscribe(
      (r: DbResult) => {
        if (r.id > 0) {
          this.snackBarService.showSuccess('Saved');
          $('#productModal').modal('hide');
          this.load();
        } else {
          this.snackBarService.showError(r.message);
        }
      },
      e => this.log('createOrUpdateWebProduct', e)
    );
  }

  remove(p: WebProduct) {
    Swal.fire({
      title: `Delete "${p.wp_name}"?`, text: 'To hide it from the website for now, set it to Hidden instead.',
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.iweb.deleteProduct(p.wp_id).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); this.load(); } else { this.snackBarService.showError(r.message); } },
        e => this.log('deleteWebProduct', e)
      );
    });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
