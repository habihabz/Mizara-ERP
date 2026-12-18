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
    private igridService: GridService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.getShops();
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
}
