import { Component, OnInit, ViewChild } from '@angular/core';
import { FormControl, FormGroup } from '@angular/forms';
import { provideNativeDateAdapter } from '@angular/material/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridApi, GridReadyEvent, RowClassParams, RowStyle } from 'ag-grid-community';
import { format } from 'date-fns';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { applyDistinctFilter } from '../../directives/distinct.filter';
import { DataTableStructure } from '../../methods/datatable.structure';
import { ReportParm } from '../../models/report.parms.model';
import { Supplier } from '../../models/supplier.model';
import { User } from '../../models/user.model';
import { IErrorLogService } from '../../services/ierror.log.service';
import { GridService } from '../../services/igrid.service';
import { IReportService } from '../../services/ireport.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ISupplierService } from '../../services/isupplier.service';
import { IuserService } from '../../services/iuser.service';

declare var $: any;

@Component({
  selector: 'app-purchase-order-report',
  templateUrl: './purchase-order-report.component.html',
  providers: [provideNativeDateAdapter()],
  styleUrl: './purchase-order-report.component.css'
})
export class PurchaseOrderReportComponent implements OnInit {
  pageLink: string = 'purchase-order-report';
  currentUser: User = new User();
  reportParms: ReportParm = new ReportParm();
  suppliers: Supplier[] = [];
  reportdata: any[] = [];
  pinnedBottomRowData: any[] = [];
  onlyPending: boolean = false;
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  gridApi!: GridApi;

  dateRangeForm = new FormGroup({
    start: new FormControl<Date | null>(null),
    end: new FormControl<Date | null>(null)
  });

  @ViewChild('purchaseOrderReportGrid') purchaseOrderReportGrid!: AgGridAngular;

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };

  defaultColDef = {
    sortable: true,
    filter: true,
    resizable: true
  };

  colDefs: ColDef[] = [];

  // Money columns shown as 'AED 1,234.00'
  currencyFields = new Set(['Unit Price', 'Vat Amt.', 'Total']);

  constructor(
    private iuserService: IuserService,
    private router: Router,
    private isupplierService: ISupplierService,
    private ireportService: IReportService,
    private dataTableStructure: DataTableStructure,
    private snackBarService: SnackBarService,
    private igridService: GridService,
    private ierrorLog: IErrorLogService
  ) {
    this.currentUser = this.iuserService.getCurrentUser();
    if (this.currentUser.u_id === 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.reportParms.rp_flag = 'false';
    this.reportParms.rp_supplier = 0;
    this.loadSuppliers();
    this.getPurchaseOrderReport();
  }

  onGridReady(event: GridReadyEvent): void {
    this.gridApi = event.api;
    setTimeout(() => {
      if (this.purchaseOrderReportGrid?.api) {
        this.igridService.resizeGridColumns(this.purchaseOrderReportGrid.api);
      }
    }, 300);
  }

  loadSuppliers(): void {
    this.isupplierService.getSuppliers().subscribe({
      next: (data: Supplier[]) => {
        this.suppliers = data || [];
      },
      error: (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSuppliers', error.message, this.currentUser.u_id);
        }
      }
    });
  }

  onSupplierChange(supplierId: any): void {
    this.reportParms.rp_supplier = Number(supplierId) || 0;
    this.getPurchaseOrderReport();
  }

  onPendingToggle(): void {
    this.reportParms.rp_flag = this.onlyPending ? 'true' : 'false';
    this.getPurchaseOrderReport();
  }

  clearFilter(): void {
    this.onlyPending = false;
    this.reportParms.rp_flag = 'false';
    this.reportParms.rp_supplier = 0;
    this.reportParms.rp_date_range = '';
    this.dateRangeForm.reset();
    if (typeof $ !== 'undefined') {
      $('#fltr_po_supplier').val('0').trigger('change.select2');
    }
    this.getPurchaseOrderReport();
  }

  getPurchaseOrderReport(): void {
    const start = this.dateRangeForm.get('start')?.value;
    const end = this.dateRangeForm.get('end')?.value;
    if (!this.onlyPending && start && end) {
      this.reportParms.rp_date_range = `${start.toLocaleDateString('en-CA')},${end.toLocaleDateString('en-CA')}`;
    } else {
      this.reportParms.rp_date_range = '';
    }

    this.reportParms.rp_flag = this.onlyPending ? 'true' : 'false';
    this.reportParms.rp_user = this.currentUser.u_id;

    this.ireportService.getPurchaseOrderReport(this.reportParms).subscribe({
      next: (data: any[]) => {
        const rows = data || [];
        if (rows.length === 0) {
          this.reportdata = [];
          this.colDefs = [];
          this.pinnedBottomRowData = [];
          return;
        }

        const rawDefs = this.dataTableStructure.getDatatableStructure(rows);
        this.colDefs = applyDistinctFilter(rawDefs).map(col => {
          const field = col.field || '';
          if (field === 'PO') {
            return { ...col, pinned: 'left', maxWidth: 100 };
          }
          if (this.currencyFields.has(field)) {
            return {
              ...col,
              type: 'rightAligned',
              valueFormatter: (params: any) => {
                const v = parseFloat(params.value);
                return isNaN(v) ? '' : 'AED ' + v.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
              }
            };
          }
          if (field.endsWith(' On')) {
            return {
              ...col,
              minWidth: 170,
              valueFormatter: (params: any) => {
                if (!params.value) return '';
                const d = new Date(params.value);
                return isNaN(d.getTime()) ? params.value : format(d, 'yyyy-MM-dd hh:mm:ss a');
              }
            };
          }
          return col;
        });

        this.reportdata = rows;
        this.pinnedBottomRowData = [this.getTotalRowData(rows)];
        setTimeout(() => {
          if (this.purchaseOrderReportGrid?.api) {
            this.igridService.resizeGridColumns(this.purchaseOrderReportGrid.api);
          }
        }, 100);
      },
      error: (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getPurchaseOrderReport', error.message, this.currentUser.u_id);
        }
      }
    });
  }

  onFilterChanged(): void {
    this.updateTotalRow();
  }

  updateTotalRow(): void {
    if (!this.gridApi) return;

    const filteredData: any[] = [];
    this.gridApi.forEachNodeAfterFilter((node) => {
      if (node.data) filteredData.push(node.data);
    });

    this.pinnedBottomRowData = filteredData.length > 0 ? [this.getTotalRowData(filteredData)] : [];
  }

  onExport(): void {
    if (this.purchaseOrderReportGrid?.api) {
      this.purchaseOrderReportGrid.api.exportDataAsCsv({
        fileName: 'PurchaseOrderReport.csv'
      });
    } else {
      this.snackBarService.showError('Grid Not Found');
    }
  }

  getRowStyleScheduled(params: RowClassParams<any, any>): RowStyle | undefined {
    if (params.data && (params.node?.rowPinned === 'bottom' || params.data['id'] === 'Total')) {
      return {
        'background-color': '#669999',
        'color': '#fff',
        'font-weight': 'bold'
      };
    }
    return undefined;
  }

  getTotalRowData(data: any[]): any {
    if (!data?.length) return {};

    const totalRow: any = { id: 'Total' };
    const keys = Object.keys(data[0]);
    let totalLabelSet = false;

    const sumFields = new Set([
      'Qty',
      'Vat Amt.',
      'Total',
      'Received Qty',
      'Pending Qty'
    ]);

    keys.forEach((key) => {
      if (sumFields.has(key)) {
        const total = data.reduce((sum, row) => {
          const val = parseFloat(row[key]);
          return sum + (isNaN(val) ? 0 : val);
        }, 0);
        totalRow[key] = parseFloat(total.toFixed(2));
      } else if (!totalLabelSet) {
        totalRow[key] = 'Total';
        totalLabelSet = true;
      } else {
        totalRow[key] = '';
      }
    });

    return totalRow;
  }
}
