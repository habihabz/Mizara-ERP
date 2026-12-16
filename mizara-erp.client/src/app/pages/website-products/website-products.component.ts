import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { WebCollection, WebProduct } from '../../models/website.model';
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
    public iweb: IWebsiteService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.iweb.getCollections().subscribe(d => this.collections = d, e => this.log('getWebCollections', e));
    this.load();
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
    $('#productModal').modal('show');
  }

  edit(p: WebProduct) {
    this.product = { ...p };
    $('#productModal').modal('show');
  }

  save() {
    const p = this.product;
    if (!p.wp_name?.trim()) { this.snackBarService.showError('Please enter the product name'); return; }
    if (!p.wp_collection) { this.snackBarService.showError('Please choose a collection'); return; }
    // empty number inputs arrive as '' or null: send null ("Ask for price")
    const num = (v: any) => (v === '' || v === null || v === undefined) ? null : Number(v);
    const item = { ...p, wp_price: num(p.wp_price), wp_old_price: num(p.wp_old_price), wp_collection: +p.wp_collection };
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
