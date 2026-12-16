import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { User } from '../../models/user.model';
import { IErrorLogService } from '../../services/ierror.log.service';
import { IShopCustomerService } from '../../services/ishop-customer.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IuserService } from '../../services/iuser.service';
declare var $: any;

/** Online Shop > Shop Customers: accounts created on shop.mizarafancy.com, their addresses, block / unblock. */
@Component({
  selector: 'app-shop-customers',
  templateUrl: './shop-customers.component.html'
})
export class ShopCustomersComponent implements OnInit {
  pageLink = 'shop-customers';
  currentUser: User = new User();
  rows: any[] = [];
  search = '';
  selected: any = null;
  addresses: any[] = [];

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('grid') grid!: AgGridAngular;
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true, resizable: true };

  colDefs: ColDef[] = [
    { headerName: 'Name', field: 'sc_name', flex: 1, minWidth: 160, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Email', field: 'sc_email', width: 210, valueFormatter: p => p.value ? p.value + (p.data.sc_email_verified_yn === 'Y' ? ' ✓' : '') : '' },
    { headerName: 'Username', field: 'sc_username', width: 130 },
    { headerName: 'Mobile', field: 'sc_phone', width: 125 },
    {
      headerName: 'Sign-in', field: 'sc_google_linked', width: 140,
      valueGetter: p => [p.data.sc_google_linked === 'Y' ? 'Google' : '', p.data.sc_has_password === 'Y' ? 'Password' : ''].filter(x => x).join(' + ')
    },
    { headerName: 'City', field: 'sc_city', width: 120 },
    { headerName: 'State', field: 'sc_state', width: 120 },
    { headerName: 'PIN', field: 'sc_pincode', width: 85 },
    { headerName: 'Addresses', field: 'sc_address_count', width: 100, cellStyle: { textAlign: 'right' } },
    { headerName: 'Joined', field: 'sc_cre_date', width: 115, valueFormatter: p => this.date(p.value) },
    { headerName: 'Last sign-in', field: 'sc_last_login', width: 125, valueFormatter: p => this.date(p.value) },
    {
      headerName: 'Status', field: 'sc_active_yn', width: 105,
      valueGetter: p => p.data.sc_active_yn !== 'Y' ? 'Blocked' : (p.data.sc_locked_yn === 'Y' ? 'Locked 15 min' : 'Active'),
      cellStyle: p => ({ color: p.value === 'Active' ? '#07533D' : '#d9534f', fontWeight: 'bold' })
    },
    {
      headerName: 'Addresses', width: 110, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'View', action: 'onView', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-map-marker', onView: (d: any) => this.view(d) }
    },
    {
      headerName: 'Access', width: 150, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Block / Unblock', action: 'onToggle', cssClass: 'btn btn-outline-danger btn-sm', icon: 'fa fa-ban', onToggle: (d: any) => this.toggle(d) }
    },
  ];

  constructor(
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private isc: IShopCustomerService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.load();
  }

  load() {
    this.isc.getShopCustomers(this.search).subscribe(d => this.rows = d, e => this.log('getShopCustomers', e));
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.grid?.api?.sizeColumnsToFit(), 100);
  }

  date(v: any): string {
    if (!v) return '';
    const d = new Date(v);
    return isNaN(d.getTime()) ? '' : d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: '2-digit' });
  }

  view(c: any) {
    this.selected = c;
    this.addresses = [];
    this.isc.getAddresses(c.sc_id).subscribe(d => this.addresses = d, e => this.log('getAddresses', e));
    $('#scAddrModal').modal('show');
  }

  toggle(c: any) {
    const block = c.sc_active_yn === 'Y';
    Swal.fire({
      title: block ? `Block ${c.sc_name}?` : `Unblock ${c.sc_name}?`,
      text: block ? 'They will be signed out and cannot sign in to the online shop.' : 'They will be able to sign in again.',
      icon: 'warning', showCancelButton: true, confirmButtonText: block ? 'Block' : 'Unblock', confirmButtonColor: block ? '#d33' : '#07533D'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.isc.setActive(c.sc_id, !block).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess(block ? 'Blocked' : 'Unblocked'); this.load(); } else { this.snackBarService.showError(r.message); } },
        e => this.log('setActive', e)
      );
    });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
