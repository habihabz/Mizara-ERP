import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Supplier } from '../../models/supplier.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { Subject, Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { ISupplierService } from '../../services/isupplier.service';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { SnackBarService } from '../../services/isnackbar.service';
import { GridService } from '../../services/igrid.service';
import { AgGridAngular } from 'ag-grid-angular';
import { IErrorLogService } from '../../services/ierror.log.service';
declare var $: any;

@Component({
  selector: 'app-suppliers',
  templateUrl: './suppliers.component.html',
  styleUrls: ['./suppliers.component.css']
})
export class SuppliersComponent implements OnInit, OnDestroy {
  pageLink: string = 'suppliers';
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  suppliers: Supplier[] = [];
  supplier: Supplier = new Supplier();
  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  private subscription: Subscription = new Subscription();
  @ViewChild('supplierGrid') supplierGrid!: AgGridAngular;


  constructor(private iuserService: IuserService,
    private router: Router,
    private isupplierService: ISupplierService,
    private ierrorLog: IErrorLogService,
    private snackBarService: SnackBarService,
    private igridService: GridService
  ) {

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id === 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Id", field: "s_id" },
    { headerName: "Name", field: "s_name" },
    { headerName: "Tax Type", field: "s_tax_type" },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit', onEdit: (data: any) => this.onAction('edit', data)
      },
    },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger', icon: 'fa fa-trash', onDelete: (data: any) => this.onAction('delete', data)
      },
    },
    { headerName: "Created By", field: "s_cre_by_name" },
    { headerName: "Created On", field: "s_cre_date" },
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
    this.isupplierService.getSupplier(data.s_id).subscribe(
      (data: Supplier) => {
        this.supplier = data;
        $('#supplierFormModal').modal('show');
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSupplier', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  async onDelete(data: any) {
    if (!(await confirmDelete('supplier', data.s_name))) return;
    this.isupplierService.deleteSupplier(data.s_id).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          this.suppliers = this.suppliers.filter(supplier => supplier.s_id !== data.s_id);
          this.isupplierService.refreshSuppliers();

          this.snackBarService.showSuccess("Successfully Removed");
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'deleteSupplier', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  onGridReady(event: GridReadyEvent) {
    this.igridService.resizeGridColumns(this.supplierGrid.api);
  }

  ngOnInit(): void {
    this.loadSuppliers();
    this.subscription.add(
      this.isupplierService.refreshSuppliers$.subscribe(() => {
        this.loadSuppliers();
      })
    );
  }

  loadSuppliers(): void {
    this.isupplierService.getSuppliers().subscribe(
      (data: Supplier[]) => {
        this.suppliers = data;

      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSuppliers', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  createOrUpdateSupplier(): void {
    this.supplier.s_cre_by = this.currentUser.u_id;
    this.isupplierService.createOrUpdateSupplier(this.supplier).subscribe(
      (data: DbResult) => {
        this.dbResult = data;
        if (data.message === "Success") {
          this.isupplierService.refreshSuppliers();

          $('#supplierFormModal').modal('hide');
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'createOrUpdateSupplier', error.message, this.currentUser.u_id);
        }
      }
    );
  }



  createSupplier(): void {
    this.supplier = new Supplier();
    $('#supplierFormModal').modal('show');
  }

  ngOnDestroy(): void {
    this.subscription.unsubscribe();
  }


}
