import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import {
  AttributeValue, Brand, Category, GST_RATES, Product, ProductFilter, ProductImage, ProductRow, ProductVariant,
  STOCK_TYPES, StockLedgerRow
} from '../../models/catalog.model';
import { MasterData } from '../../models/master.data.model';
import { RequestParms } from '../../models/requestParms';
import { User } from '../../models/user.model';
import { ICatalogService } from '../../services/icatalog.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { IMasterDataService } from '../../services/imaster.data.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IuserService } from '../../services/iuser.service';
import { IWebsiteService } from '../../services/iwebsite.service';

interface AttrGroup { at_id: number; at_name: string; at_type: string; at_filterable_yn: string; values: AttributeValue[]; }

/**
 * Catalog > Products: one product master for the shop, website and (later) POS.
 * List view with filters; the form (General / Variants & stock / Photos / Specs / Online & SEO) replaces the list while editing.
 */
@Component({
  selector: 'app-products',
  templateUrl: './products.component.html',
  styleUrls: ['./products.component.css']
})
export class ProductsComponent implements OnInit {
  pageLink = 'products';
  currentUser: User = new User();

  // masters
  categories: Category[] = [];
  brands: Brand[] = [];
  units: string[] = ['Nos'];
  attrs: AttrGroup[] = [];
  valueIndex = new Map<number, AttributeValue>();
  gstRates = GST_RATES;
  stockTypes = STOCK_TYPES;

  // list
  filter = new ProductFilter();
  rows: ProductRow[] = [];
  mode: 'list' | 'form' = 'list';

  // form
  tab = 'general';
  product: Product = new Product();
  variants: ProductVariant[] = [];
  images: ProductImage[] = [];
  specs = new Set<number>();
  variantAttrs: number[] = [];            // attributes the variants differ by
  pick: { [at_id: number]: Set<number> | undefined } = {};   // quick-create selection
  uploading = 0;
  saving = false;

  // stock panel
  stockVariant: ProductVariant | null = null;
  ledger: StockLedgerRow[] = [];
  adj = { dir: 'in', qty: null as number | null, type: 'Adjustment', remarks: '' };

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('grid') grid!: AgGridAngular;
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true, resizable: true };

  colDefs: ColDef[] = [
    {
      headerName: '', field: 'pr_image', width: 64, sortable: false, filter: false,
      cellRenderer: (p: any) => p.value
        ? `<img src="${this.iweb.imageUrl(p.value)}" style="width:42px;height:42px;object-fit:cover;border-radius:4px;margin-top:4px">`
        : `<span style="color:#d9534f" title="No photo"><i class="fa fa-picture-o"></i></span>`
    },
    { headerName: 'Code', field: 'pr_code', width: 105 },
    { headerName: 'Product', field: 'pr_name', flex: 1, minWidth: 200, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Category', field: 'pr_category_name', width: 150 },
    { headerName: 'Brand', field: 'pr_brand_name', width: 120 },
    {
      headerName: 'Price', field: 'pr_min_price', width: 125, cellStyle: { textAlign: 'right' },
      valueFormatter: p => {
        const d = p.data as ProductRow;
        if (d.pr_min_price == null) return '';
        return d.pr_min_price === d.pr_max_price ? this.money(d.pr_min_price) : `${this.money(d.pr_min_price)} – ${this.money(d.pr_max_price)}`;
      }
    },
    {
      headerName: 'Stock', field: 'pr_stock', width: 90, cellStyle: (p: any) => ({
        textAlign: 'right', fontWeight: 'bold',
        color: p.value <= 0 ? '#d9534f' : (p.data.pr_low_stock_count > 0 ? '#e08e0b' : '#07533D')
      }),
      valueFormatter: p => Number(p.value ?? 0).toString()
    },
    { headerName: 'Variants', field: 'pr_variant_count', width: 90, cellStyle: { textAlign: 'right' } },
    {
      headerName: 'Online', field: 'pr_show_online_yn', width: 100,
      valueFormatter: p => p.value === 'Y' ? ('Shown' + (p.data.pr_featured_yn === 'Y' ? ' ★' : '')) : 'Hidden'
    },
    { headerName: 'Status', field: 'pr_active_yn', width: 90, valueFormatter: p => p.value === 'Y' ? 'Active' : 'Inactive' },
    {
      headerName: 'Edit', width: 95, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-edit', onEdit: (d: any) => this.edit(d.pr_id) }
    },
    {
      headerName: 'Delete', width: 105, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: (d: any) => this.remove(d) }
    },
  ];

  constructor(
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private icat: ICatalogService,
    private imaster: IMasterDataService,
    public iweb: IWebsiteService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.icat.getCategories().subscribe(d => this.categories = d, e => this.log('getCategories', e));
    this.icat.getBrands().subscribe(d => this.brands = d, e => this.log('getBrands', e));
    const rp = new RequestParms();
    rp.type = 'Unit';
    this.imaster.getMasterDatasByType(rp).subscribe((d: MasterData[]) => {
      if (d?.length) this.units = d.map(x => x.md_name);
    }, e => this.log('getMasterDatasByType', e));
    this.loadAttributes();
    this.load();
  }

  private loadAttributes() {
    this.icat.getAttributes().subscribe(attrs => {
      this.icat.getAttributeValues().subscribe(vals => {
        this.valueIndex = new Map(vals.map(v => [v.av_id, v]));
        this.attrs = attrs.map(a => ({
          at_id: a.at_id, at_name: a.at_name, at_type: a.at_type, at_filterable_yn: a.at_filterable_yn,
          values: vals.filter(v => v.av_attribute === a.at_id)
        }));
      }, e => this.log('getAttributeValues', e));
    }, e => this.log('getAttributes', e));
  }

  load() {
    this.icat.getProducts(this.filter).subscribe(d => this.rows = d, e => this.log('getProducts', e));
  }

  clearFilter() {
    this.filter = new ProductFilter();
    this.load();
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.grid?.api?.sizeColumnsToFit(), 100);
  }

  indent(c: Category): string {
    return '    '.repeat(c.cat_level || 0) + (c.cat_level ? '└ ' : '');
  }

  money(v: any): string {
    return v == null ? '' : Number(v).toFixed(2);
  }

  // ───────────────────────── form ─────────────────────────

  add() {
    this.product = new Product();
    if (this.filter.category) this.product.pr_category = this.filter.category;
    if (this.filter.brand) this.product.pr_brand = this.filter.brand;
    const v = new ProductVariant();
    v.pv_is_default_yn = 'Y';
    this.variants = [v];
    this.images = [];
    this.specs = new Set();
    this.variantAttrs = [];
    this.pick = {};
    this.openForm();
  }

  edit(id: number) {
    this.icat.getProduct(id).subscribe(d => {
      this.product = Object.assign(new Product(), d.product);
      this.variants = d.variants.map(r => {
        const v = Object.assign(new ProductVariant(), r);
        v.opening_stock = null;
        v.sel = {};
        let ids: number[] = [];
        try { ids = (JSON.parse(r.pv_attrs_json || '[]') as any[]).map(x => x.av_id); } catch { }
        for (const avId of ids) {
          const av = this.valueIndex.get(avId);
          if (av) v.sel[av.av_attribute] = avId;
        }
        return v;
      });
      // attributes used by any variant, in attribute order
      const used = new Set<number>();
      this.variants.forEach(v => Object.keys(v.sel).forEach(k => used.add(+k)));
      this.variantAttrs = this.attrs.filter(a => used.has(a.at_id)).map(a => a.at_id);
      this.images = d.images.map(r => Object.assign(new ProductImage(), r, {
        variantRef: r.pi_variant ? (this.variants.find(v => v.pv_id === r.pi_variant) ?? null) : null
      }));
      this.specs = new Set(d.specs.map(s => s.ps_value));
      this.pick = {};
      this.openForm();
    }, e => this.log('getProduct', e));
  }

  private openForm() {
    this.tab = 'general';
    this.stockVariant = null;
    this.mode = 'form';
    window.scrollTo(0, 0);
  }

  backToList() {
    this.mode = 'list';
    this.load();
  }

  // ── variants ──
  get attrsForVariants(): AttrGroup[] {
    return this.attrs.filter(a => !this.variantAttrs.includes(a.at_id) && a.values.some(v => v.av_active_yn === 'Y'));
  }
  attr(id: number): AttrGroup | undefined {
    return this.attrs.find(a => a.at_id === id);
  }

  addVariantAttr(id: any) {
    id = +id;
    if (!id || this.variantAttrs.includes(id)) return;
    this.variantAttrs = this.attrs.filter(a => a.at_id === id || this.variantAttrs.includes(a.at_id)).map(a => a.at_id);
    this.pick[id] = new Set();
    // the attribute is now a variant option, so it is no longer a spec
    this.attr(id)?.values.forEach(v => this.specs.delete(v.av_id));
  }

  removeVariantAttr(id: number) {
    this.variantAttrs = this.variantAttrs.filter(x => x !== id);
    this.variants.forEach(v => delete v.sel[id]);
    delete this.pick[id];
  }

  togglePick(atId: number, avId: number) {
    const s = this.pick[atId] ??= new Set();
    s.has(avId) ? s.delete(avId) : s.add(avId);
  }

  /** Create a variant for every combination of the ticked values (skips combinations that already exist). */
  createCombinations() {
    const lists = this.variantAttrs.map(id => ({ id, vals: [...(this.pick[id] ?? [])] }));
    if (!lists.length || lists.some(l => !l.vals.length)) {
      this.snackBarService.showError('Tick at least one value for each option');
      return;
    }
    let combos: { [at: number]: number }[] = [{}];
    for (const l of lists) {
      combos = combos.flatMap(c => l.vals.map(v => ({ ...c, [l.id]: v })));
    }
    // fill rows that have no values yet before adding new ones
    const template = this.variants.find(v => v.pv_price != null) ?? null;
    let added = 0;
    for (const c of combos) {
      if (this.variants.some(v => this.variantAttrs.every(id => v.sel[id] === c[id]))) continue;
      let row = this.variants.find(v => !v.pv_id && this.variantAttrs.every(id => v.sel[id] == null));
      if (!row) {
        row = new ProductVariant();
        if (template) { row.pv_price = template.pv_price; row.pv_mrp = template.pv_mrp; row.pv_cost = template.pv_cost; }
        this.variants.push(row);
      }
      row.sel = { ...c };
      added++;
    }
    this.ensureDefault();
    this.pick = Object.fromEntries(this.variantAttrs.map(id => [id, new Set<number>()]));
    this.snackBarService.showSuccess(added ? `${added} variant(s) added` : 'Those variants already exist');
  }

  addVariant() {
    const last = this.variants[this.variants.length - 1];
    const v = new ProductVariant();
    if (last) { v.pv_price = last.pv_price; v.pv_mrp = last.pv_mrp; v.pv_cost = last.pv_cost; v.pv_low_stock = last.pv_low_stock; }
    this.variants.push(v);
    this.ensureDefault();
  }

  removeVariant(v: ProductVariant) {
    if (this.variants.length === 1) { this.snackBarService.showError('A product needs at least one variant'); return; }
    const go = () => {
      this.variants = this.variants.filter(x => x !== v);
      this.images.forEach(i => { if (i.variantRef === v) i.variantRef = null; });
      if (this.stockVariant === v) this.stockVariant = null;
      this.ensureDefault();
    };
    if (!v.pv_id) { go(); return; }
    Swal.fire({
      title: 'Remove this variant?', text: 'It is removed when you save. If it has sales or stock movements it is hidden instead.',
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Remove', confirmButtonColor: '#d33'
    }).then(r => { if (r.isConfirmed) go(); });
  }

  setDefault(v: ProductVariant) {
    this.variants.forEach(x => x.pv_is_default_yn = x === v ? 'Y' : 'N');
  }

  private ensureDefault() {
    const active = this.variants.filter(v => v.pv_active_yn === 'Y');
    if (!active.some(v => v.pv_is_default_yn === 'Y') && active.length) this.setDefault(active[0]);
  }

  variantLabel(v: ProductVariant): string {
    const parts = this.variantAttrs.map(id => this.valueIndex.get(v.sel[id] as number)?.av_value).filter(x => x);
    return parts.length ? parts.join(' / ') : (this.variants.length > 1 ? `Variant ${this.variants.indexOf(v) + 1}` : 'Standard');
  }

  discount(v: ProductVariant): number {
    const mrp = Number(v.pv_mrp), price = Number(v.pv_price);
    return mrp > 0 && price > 0 && mrp > price ? Math.round((mrp - price) * 100 / mrp) : 0;
  }

  // ── stock ──
  openStock(v: ProductVariant) {
    if (this.stockVariant === v) { this.stockVariant = null; return; }
    this.stockVariant = v;
    this.adj = { dir: 'in', qty: null, type: 'Adjustment', remarks: '' };
    this.loadLedger();
  }

  private loadLedger() {
    if (!this.stockVariant?.pv_id) return;
    this.icat.getStockLedger(this.stockVariant.pv_id).subscribe(d => this.ledger = d, e => this.log('getStockLedger', e));
  }

  /** Signed movement: for a stock count the entered number is the counted quantity. */
  get adjDelta(): number {
    const q = Number(this.adj.qty);
    if (!this.stockVariant || !q && q !== 0) return 0;
    if (this.adj.type === 'Stock Count') return q - Number(this.stockVariant.pv_stock);
    if (this.adj.type === 'Damage') return -Math.abs(q);
    if (this.adj.type === 'Purchase' || this.adj.type === 'Return') return Math.abs(q);
    return this.adj.dir === 'out' ? -Math.abs(q) : Math.abs(q);
  }

  saveAdjust() {
    const v = this.stockVariant;
    if (!v) return;
    if (this.adj.qty == null || (this.adj.qty as any) === '') { this.snackBarService.showError('Enter a quantity'); return; }
    const delta = this.adjDelta;
    if (!delta) { this.snackBarService.showError('Nothing to change'); return; }
    if (!this.adj.remarks.trim()) { this.snackBarService.showError('Please give a reason'); return; }
    this.icat.adjustStock(v.pv_id, delta, this.adj.type, this.adj.remarks, this.currentUser.u_id).subscribe(r => {
      if (r.id > 0) {
        v.pv_stock = Number(v.pv_stock) + delta;
        this.snackBarService.showSuccess('Stock updated');
        this.adj = { dir: 'in', qty: null, type: this.adj.type, remarks: '' };
        this.loadLedger();
      } else {
        this.snackBarService.showError(r.message);
      }
    }, e => this.log('adjustStock', e));
  }

  // ── photos ──
  onPhotos(event: Event) {
    const input = event.target as HTMLInputElement;
    const files = Array.from(input.files ?? []);
    input.value = '';
    for (const f of files) {
      if (f.size > 5 * 1024 * 1024) { this.snackBarService.showError(`${f.name} is larger than 5 MB`); continue; }
      this.uploading++;
      this.iweb.uploadImage(f).subscribe(r => {
        this.uploading--;
        this.images.push(Object.assign(new ProductImage(), { pi_file: r.file_name, pi_alt: this.product.pr_name || null }));
      }, e => {
        this.uploading--;
        this.snackBarService.showError(e?.error?.message || `Upload of ${f.name} failed`);
      });
    }
  }

  moveImage(img: ProductImage, dir: number) {
    const i = this.images.indexOf(img), j = i + dir;
    if (j < 0 || j >= this.images.length) return;
    [this.images[i], this.images[j]] = [this.images[j], this.images[i]];
  }

  removeImage(img: ProductImage) {
    this.images = this.images.filter(x => x !== img);
  }

  // ── specs ──
  get specAttrs(): AttrGroup[] {
    return this.attrs.filter(a => !this.variantAttrs.includes(a.at_id) && a.values.length);
  }
  toggleSpec(avId: number) {
    this.specs.has(avId) ? this.specs.delete(avId) : this.specs.add(avId);
  }

  yn(field: keyof Product, ev: Event) {
    (this.product as any)[field] = (ev.target as HTMLInputElement).checked ? 'Y' : 'N';
  }

  // ── save ──
  save() {
    const p = this.product;
    const num = (v: any) => (v === '' || v === null || v === undefined || isNaN(Number(v))) ? null : Number(v);
    if (!p.pr_name?.trim()) { this.tab = 'general'; this.snackBarService.showError('Please enter the product name'); return; }
    if (!p.pr_category) { this.tab = 'general'; this.snackBarService.showError('Please choose a category'); return; }
    for (const v of this.variants) {
      if (num(v.pv_price) == null) { this.tab = 'variants'; this.snackBarService.showError(`Enter the selling price of "${this.variantLabel(v)}"`); return; }
      if (this.variantAttrs.some(id => !v.sel[id])) { this.tab = 'variants'; this.snackBarService.showError(`Choose all options for "${this.variantLabel(v)}"`); return; }
      if (num(v.pv_mrp) != null && Number(v.pv_mrp) < Number(v.pv_price)) {
        this.tab = 'variants'; this.snackBarService.showError(`MRP of "${this.variantLabel(v)}" is lower than the price`); return;
      }
    }
    this.ensureDefault();

    const item = {
      ...p,
      pr_category: num(p.pr_category), pr_brand: num(p.pr_brand), pr_gst_rate: num(p.pr_gst_rate) ?? 0,
      pr_weight_g: num(p.pr_weight_g), pr_length_cm: num(p.pr_length_cm), pr_width_cm: num(p.pr_width_cm), pr_height_cm: num(p.pr_height_cm),
      pr_return_days: num(p.pr_return_days) ?? 0,
      variants: this.variants.map((v, i) => ({
        pv_id: v.pv_id, pv_sku: v.pv_sku, pv_barcode: v.pv_barcode, pv_mrp: num(v.pv_mrp), pv_price: num(v.pv_price),
        pv_cost: num(v.pv_cost), pv_low_stock: num(v.pv_low_stock), pv_weight_g: num(v.pv_weight_g),
        pv_is_default_yn: v.pv_is_default_yn, pv_sort: (i + 1) * 10, pv_active_yn: v.pv_active_yn,
        opening_stock: v.pv_id ? null : num(v.opening_stock),
        attrs: this.variantAttrs.map(id => v.sel[id]).filter(x => x)
      })),
      images: this.images.map((img, i) => ({
        pi_file: img.pi_file, pi_alt: img.pi_alt, pi_sort: (i + 1) * 10,
        pi_variant_index: img.variantRef ? this.variants.indexOf(img.variantRef) : -1
      })),
      specs: [...this.specs]
    };
    this.saving = true;
    this.icat.saveProduct(item, this.currentUser.u_id).subscribe(r => {
      this.saving = false;
      if (r.id > 0) {
        this.snackBarService.showSuccess('Saved');
        const tab = this.tab;
        this.edit(r.id);      // reload: new ids, codes, SKUs
        setTimeout(() => this.tab = tab, 400);
      } else {
        this.snackBarService.showError(r.message);
      }
    }, e => { this.saving = false; this.log('saveProduct', e); });
  }

  remove(row: ProductRow) {
    Swal.fire({
      title: `Delete "${row.pr_name}"?`, text: 'Products with sales or stock movements cannot be deleted; set them Inactive instead.',
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.icat.deleteProduct(row.pr_id).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); this.load(); } else { this.snackBarService.showError(r.message); } },
        e => this.log('deleteProduct', e)
      );
    });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
