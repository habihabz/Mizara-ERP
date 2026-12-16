import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { Brand } from '../../models/catalog.model';
import { User } from '../../models/user.model';
import { ICatalogService } from '../../services/icatalog.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IuserService } from '../../services/iuser.service';
import { IWebsiteService } from '../../services/iwebsite.service';
declare var $: any;

/** Catalog > Brands (table Make). */
@Component({
  selector: 'app-brands',
  templateUrl: './brands.component.html'
})
export class BrandsComponent implements OnInit {
  pageLink = 'brands';
  currentUser: User = new User();
  brands: Brand[] = [];
  brand: Brand = new Brand();

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('grid') grid!: AgGridAngular;
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true, resizable: true };

  colDefs: ColDef[] = [
    {
      headerName: '', field: 'ma_logo', width: 70, sortable: false, filter: false,
      cellRenderer: (p: any) => p.value
        ? `<img src="${this.iweb.imageUrl(p.value)}" style="width:44px;height:44px;object-fit:contain;margin-top:3px">`
        : `<span style="color:#bbb"><i class="fa fa-tag"></i></span>`
    },
    { headerName: 'Brand', field: 'ma_name', flex: 1, minWidth: 180, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Products', field: 'ma_product_count', width: 100, cellStyle: { textAlign: 'right' } },
    { headerName: 'Order', field: 'ma_sort', width: 80, cellStyle: { textAlign: 'right' } },
    { headerName: 'Online', field: 'ma_show_online_yn', width: 90, valueFormatter: p => p.value === 'Y' ? 'Shown' : 'Hidden' },
    { headerName: 'Status', field: 'ma_active_yn', width: 90, valueFormatter: p => p.value === 'Y' ? 'Active' : 'Inactive' },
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
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private icat: ICatalogService,
    public iweb: IWebsiteService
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
    this.icat.getBrands().subscribe(d => this.brands = d, e => this.log('getBrands', e));
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.grid?.api?.sizeColumnsToFit(), 100);
  }

  add() {
    this.brand = Object.assign(new Brand(), { ma_sort: (this.brands.length + 1) * 10 });
    $('#brandModal').modal('show');
  }

  edit(b: Brand) {
    this.brand = { ...b };
    $('#brandModal').modal('show');
  }

  save() {
    const b = this.brand;
    if (!b.ma_name?.trim()) { this.snackBarService.showError('Please enter the brand name'); return; }
    const item = {
      ma_id: b.ma_id, ma_name: b.ma_name, ma_slug: b.ma_slug, ma_logo: b.ma_logo, ma_description: b.ma_description,
      ma_show_online_yn: b.ma_show_online_yn, ma_sort: +b.ma_sort || 0, ma_active_yn: b.ma_active_yn
    };
    this.icat.saveBrand(item, this.currentUser.u_id).subscribe(
      r => {
        if (r.id > 0) {
          this.snackBarService.showSuccess('Saved');
          $('#brandModal').modal('hide');
          this.load();
        } else {
          this.snackBarService.showError(r.message);
        }
      },
      e => this.log('createOrUpdateBrand', e)
    );
  }

  remove(b: Brand) {
    Swal.fire({
      title: `Delete "${b.ma_name}"?`, text: 'To hide it for now, set it Inactive instead.',
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.icat.deleteBrand(b.ma_id).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); this.load(); } else { this.snackBarService.showError(r.message); } },
        e => this.log('deleteBrand', e)
      );
    });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
