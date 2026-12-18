import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Shop } from '../../models/shop.model';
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
    private igridService: GridService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.getShops();
    this.getLocations();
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
        this.shop = data;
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
          this.snackBarService.showSuccess('created Successfully');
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
}
