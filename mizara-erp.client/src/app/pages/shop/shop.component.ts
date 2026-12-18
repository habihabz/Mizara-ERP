import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Shop, ShopDocument, SHOP_DOCUMENT_TYPES } from '../../models/shop.model';
import { BankAccount } from '../../models/bank-account.model';
import { IBankAccountService } from '../../services/ibank-account.service';
import { CountryCode } from '../../models/country.code.model';
import { ICountryCodeSerivice } from '../../services/icountry.code.service';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { DbResult } from '../../models/dbresult.model';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { RequestParms } from '../../models/requestParms';
import { User } from '../../models/user.model';
import { IShopService } from '../../services/ishop.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { Subscription } from 'rxjs';
import { GridService } from '../../services/igrid.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { IStaffSalaryService } from '../../services/istaff-salary.service';
import { ShopLocation } from '../../models/staff-salary.model';
declare var $: any;

@Component({
  selector: 'app-shop',
  templateUrl: './shop.component.html',
  styleUrl: './shop.component.css'
})
export class ShopComponent  implements OnInit{
  pageLink: string = 'shops';
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  requestParms: RequestParms = new RequestParms();
  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  domLayout: DomLayoutType = 'autoHeight';
  shops: Shop[] = [];
  shop: Shop = new Shop();
  subscription: Subscription = new Subscription();
  @ViewChild('shopGrid') shopGrid!: AgGridAngular;


  constructor(private iuserService: IuserService, private ishopService: IShopService, private ierrorLog: IErrorLogService,private router: Router,
    private snackBarService: SnackBarService,
    private staffApi: IStaffSalaryService,
    private ibankService: IBankAccountService,
    private icountryService: ICountryCodeSerivice,
    private igridService: GridService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.getShops();
    this.getLocations();
    this.ishopService.canSeeDocuments().subscribe(r => {
      this.canDocs = !!r?.allowed;
      this.colDefs.find(c => c.colId === 'docs')!.hide = !this.canDocs;
      this.shopGrid?.api?.setColumnsVisible(['docs'], this.canDocs);
    }, () => this.canDocs = false);
    this.ibankService.getBankAccounts(0).subscribe((d: BankAccount[]) => this.banks = d, () => this.banks = []);
    this.icountryService.getCountryCodes().subscribe((d: CountryCode[]) => this.countryCodes = d, () => this.countryCodes = []);
    this.subscription.add(
      this.ishopService.refreshShops$.subscribe(() => {
        this.getShops();
      })
    );

   
  }
  getShops(): void {
    this.ishopService.getShops().subscribe(
      (data: Shop[]) => {
        this.shops = data;
        this.igridService.resizeGridColumns(this.shopGrid.api);
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getShops', error.message, this.currentUser.u_id);
        }
      }
    );
  }
  colDefs: ColDef[] = [
    { headerName: "Id",  field: "s_id", width: 80 },
    { headerName: "Name", field: "s_name", flex: 1 },
    { headerName: "Code", field: "s_code", width: 90 },
    { headerName: "GST No", field: "s_gst_no", width: 160 },
    { headerName: "City", field: "s_city", width: 120 },
    { headerName: "Default bank", field: "s_bank_account_name", width: 150 },
    {
      headerName: "Licences & documents", width: 190, sortable: false, filter: false,
      cellRenderer: (p: any) => {
        const d = p.data;
        if (!d) return '';
        const files = `${d.s_doc_count || 0} file${d.s_doc_count === 1 ? '' : 's'}`;
        return d.s_doc_alerts > 0
          ? `${files} <span style="color:#c82333;font-weight:bold" title="Expired or expiring within 30 days"><i class="fa fa-exclamation-triangle"></i> ${d.s_doc_alerts} to renew</span>`
          : files;
      }
    },
    {
      headerName: "Status",
      field: "s_active_yn",
      width: 100,
      cellRenderer: (params: any) => {
        const color = params.value === 'Y' ? '#26b99a' : '#ff0000';
        const label = params.value === 'Y' ? 'Active' : 'Inactive';
        return `<span style="color: ${color}; font-weight: bold;">${label}</span>`;
      }
    },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-edit', onEdit: (data: any) => this.onAction('edit', data)
      },
      width: 100
    },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: (data: any) => this.onAction('delete', data)
      },
      width: 100
    },
    {
      colId: 'docs', headerName: 'Documents', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Documents', action: 'onDocs', cssClass: 'btn btn-default btn-sm', icon: 'fa fa-folder-open', onDocs: (data: any) => this.openDocuments(data)
      },
      width: 130, hide: true   // shown when the user has the Shop Documents permission
    },
    {
      headerName: 'Staff check-in area', width: 210, sortable: false, filter: false,
      valueGetter: (p: any) => this.areaText(this.locations[p.data?.s_id])
    },
    {
      headerName: 'Location', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Location', action: 'onLocation', cssClass: 'btn btn-success btn-sm', icon: 'fa fa-map-marker', onLocation: (data: any) => this.openLocation(data)
      },
      width: 120
    },
    { headerName: "Created By", field: "s_cre_by_name", width: 150 },
    { headerName: "Created On", field: "s_cre_date", width: 180 },
  ];

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };
  defaultColDef = {
    sortable: true,
    filter: true
  };

  onAction(action: string, data: any) {
    switch (action) {
      case 'edit':
        this.onEdit(data);
        break;
      case 'delete':
        this.onDelete(data);
        break;
      default:
        this.snackBarService.showError(`Unknown action: ${action}`);
       break;
    }
  }

  onEdit(data: any) {

    this.ishopService.getShop(data.s_id).subscribe(
      (data: Shop) => {
        this.shop = { ...new Shop(), ...data,
          s_licence_expiry: this.dateOnly(data.s_licence_expiry), s_shop_est_expiry: this.dateOnly(data.s_shop_est_expiry) };
        $('#shopFormModal').modal('show');
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getShop', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  async onDelete(data: any) {
    if (!(await confirmDelete('shop', data.s_name))) return;

    this.ishopService.deleteShop(data.s_id).subscribe(
      (result: DbResult) => {
        if (result.message === 'Success') {
          this.shops = this.shops.filter(shop => shop.s_id !== data.s_id);
          this.shopGrid.api.applyTransaction({});
          this.igridService.resizeGridColumns(this.shopGrid.api);
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'deleteShop', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  onGridReady(event: GridReadyEvent) {
    this.igridService.resizeGridColumns(this.shopGrid.api);
  }

  openCreateShopModal() {

    this.shop = new Shop();
    $('#shopFormModal').modal('show');

  }
  createOrUpdateShop() {
    if (!this.shop.s_name || this.shop.s_name.trim() === '') {
      this.snackBarService.showError('Shop Name is required');
      return;
    }
    this.shop.s_cre_by = this.currentUser.u_id;
    this.ishopService.createOrUpdateShop(this.shop).subscribe(
      (data: DbResult) => {
        this.dbResult = data;
        if (data.message === "Success") {
          $('#shopFormModal').modal('hide');
          this.ishopService.refreshShops();
          this.snackBarService.showSuccess(this.shop.s_id ? 'Shop saved' : 'Shop created');
          this.igridService.resizeGridColumns(this.shopGrid.api);
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'createOrUpdateShop', error.message, this.currentUser.u_id);
        }
      }
    );
  }
  deleteShop(s_id: number) {

  }
  editShop(s_id: number) {

  }

  // ───────── Staff check-in area (GPS pin + allowed distance, or the shop internet IP) ─────────
  locations: { [id: number]: ShopLocation } = {};
  loc: ShopLocation = { s_id: 0, s_name: '', s_active_yn: 'Y', s_latitude: null, s_longitude: null, s_geofence_m: 100, s_wifi_ips: '', s_staff_count: 0 };
  locating = false;

  getLocations(): void {
    this.staffApi.getShopLocations().subscribe(
      (rows: ShopLocation[]) => {
        this.locations = {};
        rows.forEach(r => this.locations[r.s_id] = r);
        this.shopGrid?.api?.refreshCells({ force: true });
      },
      (error: any) => { if (error.status !== 401 && error.status !== 403) this.ierrorLog.createLog(this.pageLink, 'getShopLocations', error.message, this.currentUser.u_id); }
    );
  }

  areaText(l?: ShopLocation): string {
    if (!l) return '';
    const parts: string[] = [];
    if (l.s_latitude != null) parts.push(`GPS ${l.s_geofence_m} m`);
    if (l.s_wifi_ips) parts.push('Wi-Fi IP');
    return parts.length ? parts.join(' + ') : 'Not set (staff cannot start)';
  }

  openLocation(data: any) {
    const l = this.locations[data.s_id];
    this.loc = l ? { ...l, s_wifi_ips: l.s_wifi_ips || '' }
      : { s_id: data.s_id, s_name: data.s_name, s_active_yn: data.s_active_yn, s_latitude: null, s_longitude: null, s_geofence_m: 100, s_wifi_ips: '', s_staff_count: 0 };
    $('#shopLocationModal').modal('show');
  }

  /** Fills the pin from this device (stand inside the shop). */
  useDeviceLocation() {
    if (!navigator.geolocation) { this.snackBarService.showError('This browser cannot read the location'); return; }
    this.locating = true;
    navigator.geolocation.getCurrentPosition(
      pos => {
        this.locating = false;
        this.loc.s_latitude = +pos.coords.latitude.toFixed(6);
        this.loc.s_longitude = +pos.coords.longitude.toFixed(6);
        this.snackBarService.showSuccess(`Location read (accuracy about ${Math.round(pos.coords.accuracy)} m)`);
      },
      err => { this.locating = false; this.snackBarService.showError(err.message || 'Could not read the location'); },
      { enableHighAccuracy: true, timeout: 20000, maximumAge: 0 });
  }

  /** Adds the public IP of this connection (use it while connected to the shop Wi-Fi). */
  addMyIp() {
    this.staffApi.whatIsMyIp().subscribe(r => {
      const list = (this.loc.s_wifi_ips || '').split(',').map(s => s.trim()).filter(s => s);
      if (!r.ip) { this.snackBarService.showError('Could not read the IP'); return; }
      if (!list.includes(r.ip)) list.push(r.ip);
      this.loc.s_wifi_ips = list.join(', ');
      this.snackBarService.showSuccess('Added ' + r.ip);
    }, () => this.snackBarService.showError('Could not read the IP'));
  }

  get mapLink(): string {
    return this.loc.s_latitude != null ? `https://www.google.com/maps?q=${this.loc.s_latitude},${this.loc.s_longitude}` : '';
  }

  saveLocation() {
    const l = this.loc;
    const body: ShopLocation = { ...l,
      s_latitude: l.s_latitude === null || (l.s_latitude as any) === '' ? null : +l.s_latitude,
      s_longitude: l.s_longitude === null || (l.s_longitude as any) === '' ? null : +l.s_longitude,
      s_geofence_m: +l.s_geofence_m || 100 };
    this.staffApi.updateShopLocation(body).subscribe((r: DbResult) => {
      if (r.id > 0) { this.snackBarService.showSuccess(r.message); $('#shopLocationModal').modal('hide'); this.getLocations(); }
      else this.snackBarService.showError(r.message);
    }, (e: any) => this.snackBarService.showError(e?.error?.message || 'Could not save'));
  }

  // ───────── Settings form helpers ─────────
  get renewShops(): Shop[] { return this.shops.filter(s => s.s_doc_alerts > 0); }
  canDocs = false;
  banks: BankAccount[] = [];
  countryCodes: CountryCode[] = [];
  currencies = [
    { code: 'INR', name: 'Indian Rupee' }, { code: 'USD', name: 'US Dollar' }, { code: 'EUR', name: 'Euro' }, { code: 'GBP', name: 'Pound Sterling' }
  ];
  indianStates = ['Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chhattisgarh', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh',
    'Jharkhand', 'Karnataka', 'Kerala', 'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha', 'Punjab',
    'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura', 'Uttar Pradesh', 'Uttarakhand', 'West Bengal', 'Andaman and Nicobar Islands',
    'Chandigarh', 'Dadra and Nagar Haveli and Daman and Diu', 'Delhi', 'Jammu and Kashmir', 'Ladakh', 'Lakshadweep', 'Puducherry'];

  /** Country codes, one entry per code (several countries share +1). */
  get countryCodeOptions(): { code: string; label: string }[] {
    const seen = new Map<string, string>();
    for (const c of this.countryCodes) seen.set(c.cc_code, seen.has(c.cc_code) ? `${seen.get(c.cc_code)}, ${c.cc_name}` : c.cc_name);
    if (this.shop.s_country_code && !seen.has(this.shop.s_country_code)) seen.set(this.shop.s_country_code, '');
    return [...seen.entries()].map(([code, names]) => ({ code, label: names ? `${names} ${code}` : code }));
  }

  /** This shop's accounts first, then accounts without a shop, then the rest (active only, plus the one chosen). */
  get bankOptions(): BankAccount[] {
    const rank = (b: BankAccount) => b.ba_shop === this.shop.s_id ? 0 : !b.ba_shop ? 1 : 2;
    return this.banks.filter(b => b.ba_active_yn === 'Y' || b.ba_id === this.shop.s_bank_account)
      .sort((a, b) => rank(a) - rank(b) || a.ba_name.localeCompare(b.ba_name));
  }

  /** The PAN is characters 3–12 of the GSTIN: fill it when empty, warn when the GSTIN does not look right. */
  get gstWarning(): string {
    const g = (this.shop.s_gst_no || '').toUpperCase().replace(/\s/g, '');
    if (!g) return '';
    if (!/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][0-9A-Z]Z[0-9A-Z]$/.test(g)) return 'Should be 15 characters, like 32ABCDE1234F1Z5';
    const pan = (this.shop.s_pan_no || '').toUpperCase();
    if (pan && g.substring(2, 12) !== pan) return `The PAN inside it is ${g.substring(2, 12)}`;
    return '';
  }
  fillPanFromGst() {
    const g = (this.shop.s_gst_no || '').toUpperCase().replace(/\s/g, '');
    this.shop.s_gst_no = g || null;
    if (g.length === 15 && !this.shop.s_pan_no) this.shop.s_pan_no = g.substring(2, 12);
  }

  expiryState(date: string | null): string {
    if (!date) return '';
    const days = Math.floor((new Date(date).getTime() - new Date(new Date().toDateString()).getTime()) / 86400000);
    return days < 0 ? 'Expired' : days <= 30 ? 'Expiring' : 'Valid';
  }

  private dateOnly(v: any): string | null { return v ? String(v).substring(0, 10) : null; }

  // ───────── Legal documents ─────────
  documentTypes = SHOP_DOCUMENT_TYPES;
  docShop: Shop | null = null;
  documents: ShopDocument[] = [];
  doc: ShopDocument = new ShopDocument();
  uploading = false;
  newFileName = '';
  private newFile: File | null = null;

  openDocuments(shop: Shop) {
    if (!this.canDocs) { this.snackBarService.showError('You do not have the Shop Documents permission'); return; }
    this.docShop = shop;
    this.newDocument();
    this.loadDocuments();
    $('#shopFormModal').modal('hide');
    $('#shopDocsModal').modal('show');
  }

  loadDocuments() {
    if (!this.docShop) return;
    this.ishopService.getShopDocuments(this.docShop.s_id).subscribe(
      (d: ShopDocument[]) => this.documents = d,
      (e: any) => this.snackBarService.showError(e?.status === 403 ? 'You do not have the Shop Documents permission' : 'Could not load the documents'));
  }

  newDocument() {
    this.doc = new ShopDocument();
    this.doc.sd_shop = this.docShop?.s_id || 0;
    this.newFile = null;
    this.newFileName = '';
  }

  editDocument(d: ShopDocument) {
    this.doc = { ...d, sd_issue_date: this.dateOnly(d.sd_issue_date), sd_expiry_date: this.dateOnly(d.sd_expiry_date) };
    this.newFile = null;
    this.newFileName = '';
  }

  onDocFile(event: any) {
    const f: File | undefined = event.target?.files?.[0];
    event.target.value = '';
    if (!f) return;
    if (f.size > 10 * 1024 * 1024) { this.snackBarService.showError('File is too large (max 10 MB)'); return; }
    this.newFile = f;
    this.newFileName = f.name;
  }

  saveDocument() {
    const d = this.doc;
    if (!d.sd_type?.trim()) { this.snackBarService.showError('Choose the document type'); return; }
    if (!d.sd_id && !this.newFile) { this.snackBarService.showError('Attach the document file'); return; }
    if (d.sd_issue_date && d.sd_expiry_date && d.sd_expiry_date < d.sd_issue_date) { this.snackBarService.showError('Expiry date is before the issue date'); return; }
    const save = () => this.ishopService.createOrUpdateShopDocument(d).subscribe(
      (r: DbResult) => {
        this.uploading = false;
        if (r.id > 0) {
          this.snackBarService.showSuccess(r.message);
          this.newDocument();
          this.loadDocuments();
          this.getShops();
        } else this.snackBarService.showError(r.message);
      },
      (e: any) => { this.uploading = false; this.snackBarService.showError(e?.error?.message || 'Could not save the document'); });
    this.uploading = true;
    if (!this.newFile) { d.sd_file_path = null; save(); return; }
    this.ishopService.uploadShopDocument(this.newFile).subscribe(
      res => { d.sd_file_path = res.file_path; d.sd_file_name = res.file_name; save(); },
      (e: any) => { this.uploading = false; this.snackBarService.showError(e?.error?.message || 'Upload failed'); });
  }

  async deleteDocument(d: ShopDocument) {
    if (!(await confirmDelete('document', `${d.sd_type}${d.sd_number ? ' ' + d.sd_number : ''}`))) return;
    this.ishopService.deleteShopDocument(d.sd_id).subscribe((r: DbResult) => {
      if (r.id > 0) { this.snackBarService.showSuccess(r.message); if (this.doc.sd_id === d.sd_id) this.newDocument(); this.loadDocuments(); this.getShops(); }
      else this.snackBarService.showError(r.message);
    }, () => this.snackBarService.showError('Could not delete the document'));
  }

  /** Opens the file in a new tab (the tab is opened first so the browser does not block it). */
  openDocumentFile(d: ShopDocument) {
    const tab = window.open('', '_blank');
    this.ishopService.getShopDocumentFile(d.sd_id).subscribe(blob => {
      const url = URL.createObjectURL(blob);
      if (tab) tab.location.href = url; else window.open(url, '_blank');
      setTimeout(() => URL.revokeObjectURL(url), 60000);
    }, () => { tab?.close(); this.snackBarService.showError('The file could not be opened'); });
  }

  statusText(d: ShopDocument): string {
    if (d.sd_days_left == null) return 'No expiry';
    if (d.sd_days_left < 0) return `Expired ${-d.sd_days_left} day${d.sd_days_left === -1 ? '' : 's'} ago`;
    if (d.sd_days_left === 0) return 'Expires today';
    return d.sd_status === 'Expiring' ? `Expires in ${d.sd_days_left} day${d.sd_days_left === 1 ? '' : 's'}` : 'Valid';
  }
  pillClass(status: string): string { return (status || '').replace(' ', '-').toLowerCase(); }
  fileIcon(name: string | null): string { return /\.pdf$/i.test(name || '') ? 'fa-file-pdf-o' : 'fa-file-image-o'; }
}
