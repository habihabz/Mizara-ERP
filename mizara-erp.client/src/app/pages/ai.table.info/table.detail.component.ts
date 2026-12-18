import { Component, OnInit, OnDestroy } from '@angular/core';
import { Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { Router } from '@angular/router';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { format } from 'date-fns';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { SnackBarService } from '../../services/isnackbar.service';
import { TableDetail } from '../../models/table.detail.model';
import { ITableDetailService } from '../../services/itableDetail.service';
import { TableRemark } from '../../models/table.remark.model';

declare var $: any;

@Component({
  selector: 'app-table-detail',
  templateUrl: './table.detail.component.html',
  styleUrl: './table.detail.component.css'
})
export class TableDetailComponent implements OnInit, OnDestroy {

  pageLink: string = 'table-details';

  tableDetails: TableDetail[] = [];
  tableDetail: TableDetail = new TableDetail();
  tableRemarks: TableRemark[] = [];
  tableRemark: TableRemark = new TableRemark();
  pagination = true;
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];

  domLayout: DomLayoutType = 'autoHeight';

  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  subscription: Subscription = new Subscription();

  constructor(
    private iuserService: IuserService,
    private snackBarService: SnackBarService,
    private itableDetailService: ITableDetailService,
    private ierrorLog: IErrorLogService,
    private isnackbarService: SnackBarService,
    private router: Router
  ) {
    this.currentUser = iuserService.getCurrentUser();

    if (this.currentUser.u_id === 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.getTableRemarks();
  }

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };

  defaultColDef = {
    sortable: true,
    filter: true
  };

  colDefs: ColDef[] = [
    { headerName: "ID", field: "td_id" },
    { headerName: "Table Name", field: "td_table_name" },
    { headerName: "Column Name", field: "td_column_name" },
    {
      headerName: "Remarks",
      field: "td_remarks",
      width: 1200,
      editable: true,
      cellStyle: { backgroundColor: '#f0f0f0', color: 'black' },
      valueSetter: (params) => {
        this.updateColumnRemarks(params.newValue, params.data);
        return true;
      }
    },
  ];

  onAction(action: string, data: any) {
    switch (action) {
      case 'edit':
        this.onEdit(data);
        break;

      default:
        this.isnackbarService.showError("Unknown Action: " + action);
    }
  }

  getTableRemarks() {
    this.itableDetailService.getTableRemarks().subscribe(
      (data: TableRemark[]) => {
        this.tableRemarks = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'getTableRemarks',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }

  getTableDetails(id: number) {
    this.itableDetailService.getTableDetails(id).subscribe(
      (data: TableDetail[]) => {
        this.tableDetails = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'getTableDetails',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }

  onEdit(data: any) {
    this.itableDetailService.getTableDetail(data.td_id).subscribe(
      (detail: TableDetail) => {
        this.tableDetail = detail;
        $('#tableInfoFormModal').modal('show');
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'getTableDetail',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }

  createOrUpdateTableDetail() {
    this.itableDetailService.createOrUpdateTableDetail(this.tableDetail).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {
          this.itableDetailService.refreshTableDetail();
          $('#tableInfoFormModal').modal('hide');
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'createOrUpdateTableDetail',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }

  createTableDetail() {
    this.tableDetail = new TableDetail();
    $('#tableInfoFormModal').modal('show');
  }

  onGridReady(event: GridReadyEvent) {
    event.api.sizeColumnsToFit();
  }

  ngOnDestroy(): void {
    this.subscription.unsubscribe();
  }

  OnTableNameChange(id: number) {
    this.getTableDetails(id);
    this.getTableRemark(id);

  }

  onTableRemarksChange() {
    this.updateTableRemark();
  }

  updateTableRemark() {
    this.itableDetailService.updateTableRemark(this.tableRemark).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {

          // Update only the changed remark in the array
          const index = this.tableRemarks.findIndex(x => x.tr_id === this.tableRemark.tr_id);

          if (index !== -1) {
            this.tableRemarks[index] = { ...this.tableRemark }; // update local list
            $('#tr_id')
              .val(this.tableRemark.tr_id)
              .trigger('change');
          }

        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'updateTableRemark',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }
  getTableRemark(id: number) {
    this.itableDetailService.getTableRemark(id).subscribe(
      (result: TableRemark) => {
        this.tableRemark = result;
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'getTableRemark',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }
  updateColumnRemarks(newValue: any, data: any): void {
    this.tableDetail = data;
    this.tableDetail.td_remarks = newValue;
    this.itableDetailService.updateColumnRemarks(this.tableDetail).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          const index = this.tableDetails.findIndex(x => x.td_id === this.tableDetail.td_id);
          if (index !== -1) {
            this.tableDetails[index] = { ...this.tableDetail };
          }
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(
          this.pageLink,
          'updateColumnRemarks',
          error.message,
          this.currentUser.u_id
        );
      }
    );
  }

}
