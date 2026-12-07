import { OnInit, ViewChild, ElementRef } from '@angular/core';
import { Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { SerialNumber } from '../../models/serial.number.model';
import { ISerialNumberService } from '../../services/iserial.number.service';
import { Component } from '@angular/core';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridApi, Column, GridReadyEvent, RowClassParams } from 'ag-grid-community';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { ICustomerService } from '../../services/icustomer.service';
import { ISalesOrderService } from '../../services/isales.order.service';
import { SalesOrder } from '../../models/sales.order.model';
import { FormControl, FormGroup, NgForm } from '@angular/forms';
import { SerialNo } from '../../models/serialNos.model';
import { RequestParms } from '../../models/requestParms';
import { DbResult } from '../../models/dbresult.model';
import { Customer } from '../../models/customer.model';
import { SalesOrderDetail } from '../../models/sales.order.detail.model';
import { SnackBarService } from '../../services/isnackbar.service';
import { IExcelService } from '../../services/iexcel.service';
import { GridService } from '../../services/igrid.service';
import { provideNativeDateAdapter } from '@angular/material/core';
import { SalesOrderParms } from '../../models/sales.order.parms.model';
import * as ExcelJS from 'exceljs';
import { saveAs } from 'file-saver';
import { MasterData } from '../../models/master.data.model';
import { IMasterDataService } from '../../services/imaster.data.service';
import { environment } from '../../../environments/environment';
import { ICommonService } from '../../services/icommon.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { format } from 'date-fns';
import { IWarrantyCostService } from '../../services/iwarranty.cost.service';
import { WarrantyCost } from '../../models/warranty.cost.model';
import { ISalesCategoryService } from '../../services/isales.category.service';
import { SalesCategory } from '../../models/sales.category.model';
import { MatInput } from '@angular/material/input';
import { IMenuService } from '../../services/imenu.service';
import Swal from 'sweetalert2';
import { Menu } from '../../models/menu.model';
import { DistinctFilterComponent } from '../../directives/distinct.filter';

declare var $: any;

@Component({
  selector: 'app-sales-order',
  providers: [provideNativeDateAdapter()],
  templateUrl: './sales-order.component.html',
  styleUrl: './sales-order.component.css'
})
export class SalesOrderComponent implements OnInit {
  pageLink: string = 'sales-orders';
  vatRate = environment.vatRate;
  pagination = true;
  paginationPageSize5 = 5;
  paginationPageSizeSelector5 = [5, 10, 20, 50, 100];
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  currentUser: User = new User();
  serialNo: string = '';
  salesOrders: SalesOrder[] = [];
  salesOrder: SalesOrder = new SalesOrder();
  serialNumber: SerialNumber = new SerialNumber();
  serialNumbersForDetails: SalesOrderDetail[] = [];
  salesOrderDetail: SalesOrderDetail = new SalesOrderDetail();
  salesOrderDetails: SalesOrderDetail[] = [];
  requestParms: RequestParms = new RequestParms();
  customers: Customer[] = [];
  subscription: Subscription = new Subscription();
  fileName: string = '';
  total_sales_price: number = 0;
  total_vat_amt: number = 0;
  total_amount: number = 0;
  salesOrderParms: SalesOrderParms = new SalesOrderParms();
  dateRangeForm = new FormGroup({
    start: new FormControl<Date | null>(null),
    end: new FormControl<Date | null>(null),
  });
  ramSizes: MasterData[] = [];
  hardDiskTypes: MasterData[] = [];
  hardDiskSizes: MasterData[] = [];
  salesCategories: MasterData[] = [];
  warrantyDuraions: MasterData[] = [];
  warrantyAmounts: MasterData[] = [];
  paymentModes: MasterData[] = [];
  sd_price: number = 0;
  salesPrice: number = 0;
  editDate: Date | null = null;
  warrentyExpiryDate: string = "";
  warrantyCost: WarrantyCost = new WarrantyCost();
  baseMonths: number = 3;
  salesCategory: SalesCategory = new SalesCategory();
  canDeleteSale: boolean = false;
  editingSerialNo: string = '';
  loadingDetail: boolean = false;
  fltr_invoice_no: string = '';
  rowSelection: any = { mode: 'multiRow', headerCheckbox: false, isRowSelectable: (node: any) => this.canDeleteOrder(node.data) };
  selectedCount: number = 0;

  @ViewChild('salesOrdersGrid') salesOrdersGrid!: AgGridAngular;
  @ViewChild('salesOrderDetailsGrid') salesOrderDetailsGrid!: AgGridAngular;
  @ViewChild('serialNumbersGrid') serialNumbersGrid!: AgGridAngular;


  @ViewChild('form', { static: true }) form!: NgForm;
  @ViewChild('serialNoInput') serialNoInput!: ElementRef;
  @ViewChild('invoiceDateInput', { read: MatInput }) invoiceDateInput!: MatInput;

  constructor(
    private iuserService: IuserService,
    private elRef: ElementRef,
    private router: Router,
    private imasterDataService: IMasterDataService,
    private icustomerService: ICustomerService,
    private isalesOrderService: ISalesOrderService,
    private isalesCategoryService: ISalesCategoryService,
    private iserialNumbersService: ISerialNumberService,
    private snackBarService: SnackBarService,
    private iexcelService: IExcelService,
    private igridService: GridService,
    private icommonService: ICommonService,
    private ierrorLog: IErrorLogService,
    private iwarrantyService: IWarrantyCostService,
    private imenuService: IMenuService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id === 0) {
      this.router.navigate(['login']);
    }
    // this.salesOrder.so_invoice_date = new Date().toISOString().split('T')[0];
    this.salesOrder.so_invoice_date = new Date().toString();
  }
  colDefs: ColDef[] = [
    { headerName: "Id", field: "so_id" },
    { headerName: "Customer", field: "so_customer_name" },
    {
      headerName: "Invoice Date",
      field: "so_invoice_date",
      valueFormatter: (params) => {
        if (!params.value) return '';
        const date = new Date(params.value);
        return isNaN(date.getTime()) ? '' : format(date, 'yyyy-MM-dd');
      },
    },
    { headerName: "Quantity", field: "so_qty" },
    { headerName: "Sales Price", field: "so_sales_price" },
    { headerName: "VAT Amount", field: "so_vat_amt" },
    { headerName: "Total Price", field: "so_total_price" },
    {
      headerName: 'Post', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Post', action: 'onPost', cssClass: 'btn btn-warning', icon: 'fa fa-check',
        disable: (data: any) => data.so_posted_yn == 'Y' ? true : false,
        onPost: (data: any) => this.onAction('post', data)
      },
    },
    {
      headerName: 'Details', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Details', action: 'onDetails', cssClass: 'btn btn-primary', icon: 'fa fa-list', onDetails: (data: any) => this.onAction('details', data)
      },
    },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit',
        disable: (data: any) => data.so_posted_yn == 'Y' ? true : false,
        onEdit: (data: any) => this.onAction('edit', data)
      },
    },
    {
      headerName: 'Delete', colId: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger', icon: 'fa fa-trash',
        disable: (data: any) => data.so_posted_yn == 'Y' && !this.canDeleteSale,
        onDelete: (data: any) => this.onAction('delete', data)
      },
    },
    { headerName: "Created By", field: "so_cre_by_name" },
    {
      headerName: "Created On",
      field: "so_cre_date",
      valueFormatter: (params) => {
        return format(new Date(params.value), 'yyyy-MM-dd HH:mm:ss');
      },
    }
  ];

  sdcolDefs: ColDef[] = [
    { headerName: "Id", field: "sn_id", width: 100 },
    { headerName: "Serial Number", field: "sn_serial_no" },
    { headerName: "Original Serial No", field: "sn_original_no" },
    { headerName: "Sales Category", field: "sd_sales_category_name", filter: DistinctFilterComponent },
    { headerName: "Make", field: "sn_make_name", filter: DistinctFilterComponent },
    { headerName: "Model", field: "sn_model_name", filter: DistinctFilterComponent },
    { headerName: "Processor", field: "sn_processor_name", filter: DistinctFilterComponent },
    { headerName: "Selling Price", field: "sd_price" },
    { headerName: "Hard Disk", field: "sn_hard_disk_size", filter: DistinctFilterComponent },
    { headerName: "RAM", field: "sn_ram_size", filter: DistinctFilterComponent },
    { headerName: "Sold Hard Disk", field: "sd_s_harddisk_name", filter: DistinctFilterComponent },
    { headerName: "Sold Hard Disk Size", field: "sd_s_harddisk_size", filter: DistinctFilterComponent },
    { headerName: "Sold Ram Size", field: "sd_s_ram_size", filter: DistinctFilterComponent },
    { headerName: "Order Number", field: "sd_ref_order" },
    { headerName: "Invoice No", field: "sd_invoice_no" },
    { headerName: "Extended Warranty Y/N", field: "sd_warranty_yn" },
    { headerName: "Warranty Duration (Month)", field: "sd_wd_duration" },
    {
      headerName: "Warranty Expire Date", field: "sd_warranty_expiry_date",
      valueFormatter: (params) => {
        if (!params.value) return '';
        const date = new Date(params.value);
        return isNaN(date.getTime()) ? '' : format(date, 'yyyy-MM-dd');
      },
    },
    { headerName: "Warranty Cost", field: "sd_warranty_cost" },
    { headerName: "Payment Mode", field: "sd_payment_mode_name", filter: DistinctFilterComponent },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Edit', action: 'onEditSOD', cssClass: 'btn btn-info', icon: 'fa fa-edit', onEditSOD: (data: any) => this.onAction('editSOD', data)
      },
    },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Delete', action: 'onDeleteSOD', cssClass: 'btn btn-danger', icon: 'fa fa-trash', onDeleteSOD: (data: any) => this.onAction('deleteSOD', data)
      },
    }
  ];

  sncolDefs: ColDef[] = [
    { headerName: "Id", field: "sd_id", width: 100 },
    { headerName: "Serial Number", field: "sn_serial_no" },
    { headerName: "Original Serial No", field: "sn_original_no" },
    { headerName: "Sales Category", field: "sd_sales_category_name", filter: DistinctFilterComponent },
    { headerName: "Make", field: "sn_make_name", filter: DistinctFilterComponent },
    { headerName: "Model", field: "sn_model_name", filter: DistinctFilterComponent },
    { headerName: "Processor", field: "sn_processor_name", filter: DistinctFilterComponent },
    { headerName: "Hard Disk", field: "sn_hard_disk_size", filter: DistinctFilterComponent },
    { headerName: "RAM", field: "sn_ram_size", filter: DistinctFilterComponent },
    { headerName: "Sold Hard Disk", field: "sd_s_harddisk_name", filter: DistinctFilterComponent },
    { headerName: "Sold Hard Disk Size", field: "sd_s_harddisk_size", filter: DistinctFilterComponent },
    { headerName: "Sold Ram Size", field: "sd_s_ram_size", filter: DistinctFilterComponent },
    { headerName: "Selling Price", field: "sd_price" },
    { headerName: "Order Number", field: "sd_ref_order" },
    { headerName: "Invoice No", field: "sd_invoice_no" },
    { headerName: "Warranty Y/N", field: "sd_warranty_yn" },
    { headerName: "Warranty Duration (Month)", field: "sd_wd_duration" },
    { headerName: "Warranty Expire Date", field: "sd_warranty_expiry_date" ,
       valueFormatter: (params) => {
        if (!params.value) return '';
        const date = new Date(params.value);
        return isNaN(date.getTime()) ? '' : format(date, 'yyyy-MM-dd');
      },},
    { headerName: "Warranty Cost", field: "sd_warranty_cost" },
    { headerName: "Payment Mode", field: "sd_payment_mode_name", filter: DistinctFilterComponent },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Delete', action: 'onDeleteSN', cssClass: 'btn btn-danger', icon: 'fa fa-trash',
        disable: () => this.salesOrder.so_posted_yn == 'Y' && !this.canDeleteSale,
        onDeleteSN: (data: any) => this.onAction('deleteSN', data)
      },
    }
  ];

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };
  defaultColDef = {
    sortable: true,
    filter: true
  };

  gridOptions = {
    columnDefs: this.sncolDefs,
    getRowClass: (params: RowClassParams) => {
      return params.data.sd_returned_yn === 'Y' ? 'row-returned' : '';
    }
  };

  ngOnInit(): void {
    this.getSalesOrders();
    this.subscription.add(
      this.isalesOrderService.refreshSalesOrders$.subscribe(() => {
        this.getSalesOrders();
      })

    );
    this.getMasterDatasByType("HardDiskType", (data) => { this.hardDiskTypes = data; });
    this.getMasterDatasByType("HardDiskSize", (data) => { this.hardDiskSizes = data; });
    this.getMasterDatasByType("RamSize", (data) => { this.ramSizes = data; });
    this.getMasterDatasByType("SalesCategory", (data) => { this.salesCategories = data; });
    this.getMasterDatasByType("WarrantyDuration", (data) => { this.warrantyDuraions = data; });
    this.getMasterDatasByType("WarrantyAmount", (data) => { this.warrantyAmounts = data; });
    this.getMasterDatasByType("PaymentMode", (data) => { this.paymentModes = data; });
    this.loadCustomers();
    this.checkOptionAllocatedByValue('DeleteRecentSale');
    this.checkOptionAllocatedByValue('DeleteOldSale');
  }

  getMasterDatasByType(masterType: string, callback: (data: MasterData[]) => void): void {
    this.requestParms = new RequestParms();
    this.requestParms.type = masterType;
    this.imasterDataService.getMasterDatasByType(this.requestParms).subscribe(
      (data: MasterData[]) => {
        callback(data);  // Pass the data to the callback function
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getMasterDatasByType', error.message, this.currentUser.u_id);
        }
        callback([]);  // Pass an empty array if there's an error
      }
    );
  }

  getSalesOrders() {
    if (this.fltr_invoice_no.trim() != '') {
      this.getSalesOrdersByInvoiceNo();
      return;
    }
    this.salesOrderParms.user = this.currentUser.u_id;
    const start = this.dateRangeForm.get('start')?.value;
    const end = this.dateRangeForm.get('end')?.value;
    if (start && end) {
      this.salesOrderParms.dateRange = start.toLocaleDateString('en-CA') + "," + end.toLocaleDateString('en-CA');
    }
    this.isalesOrderService.getSalesOrders(this.salesOrderParms).subscribe(
      (data: SalesOrder[]) => {
        this.salesOrders = data;
        this.salesOrdersGrid.api.applyTransaction({});
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesOrders', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  getSalesOrdersByInvoiceNo() {
    const requestParms = new RequestParms();
    requestParms.details = this.fltr_invoice_no.trim();
    requestParms.flag = this.salesOrderParms.onlyPending ? 'true' : 'false';
    requestParms.user = this.currentUser.u_id;
    this.isalesOrderService.getSalesOrdersByInvoiceNo(requestParms).subscribe(
      (data: SalesOrder[]) => {
        this.salesOrders = data;
        this.salesOrdersGrid.api.applyTransaction({});
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesOrdersByInvoiceNo', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  loadCustomers(): void {
    this.icustomerService.getCustomers().subscribe(
      (data: Customer[]) => {
        this.customers = data;
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getCustomers', error.message, this.currentUser.u_id);
        }
      }
    );
  }


  onAction(action: string, data: any) {
    switch (action) {
      case 'details':
        this.onDetails(data);
        break;
      case 'edit':
        this.onEdit(data);
        break;
      case 'delete':
        this.onDelete(data);
        break;
      case 'editSOD':
        this.onEditSOD(data);
        break;
      case 'deleteSOD':
        this.onDeleteSOD(data);
        break;
      case 'deleteSN':
        this.onDeleteSN(data);
        break;
      case 'post':
        this.onPost(data);
        break;
      default:
        this.snackBarService.showError("Unknown Action " + action);;
    }
  }

  onGridReady(event: GridReadyEvent) {
    if (event.api) {
      event.api.sizeColumnsToFit();
    }
  }

  onDetails(data: any) {
    this.isalesOrderService.getSalesOrder(data.so_id).subscribe(
      (data: SalesOrder) => {
        this.salesOrder = data;
        this.getSerialNumbersBySalesOrder(data.so_id);
        this.setSelect2Values();
        this.disableFormControls();
        $('#salesOrderDetailModal').modal('show');
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesOrder', error.message, this.currentUser.u_id);
        }
      }
    );
  }
  onEdit(data: any) {
    this.clearSalesOrder();
    this.getSerialNumbersBySalesOrder(data.so_id);

    this.isalesOrderService.getSalesOrder(data.so_id).subscribe(
      (result: SalesOrder) => {
        this.salesOrder = result;
        this.editDate = new Date(result.so_invoice_date);
        this.invoiceDateInput.value = this.editDate;
        this.setSelect2Values();
        this.enableFormControls();
        $('#salesOrderFormModal').modal('show');
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesOrder', error.message, this.currentUser.u_id);
        }
      }
    );
  }
  onDelete(data: any) {
    const posted = data.so_posted_yn == 'Y';
    this.getSalesOrderDeleteInfo(data.so_id, 'Order', posted, (reason: string) => this.deleteSalesOrder(data, reason));
  }
  onPost(data: any) {
    if (data.so_id != 0) {
      this.requestParms = new RequestParms();
      this.requestParms.user = this.currentUser.u_id;
      this.requestParms.id = data.so_id;
      this.isalesOrderService.postSalesOrder(this.requestParms).subscribe(
        (result: DbResult) => {
          if (result.message === "Success") {
            this.getSalesOrders();
            this.snackBarService.showSuccess("Successfully Posted");

          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => {
          if (error.status !== 401) {
            this.ierrorLog.createLog(this.pageLink, 'postSalesOrder', error.message, this.currentUser.u_id);
          }
        }
      );
    } else {
      this.snackBarService.showError("No Data Found");
    }

  }
  onDeleteSOD(data: any) {
    Swal.fire({
      icon: 'warning',
      title: 'Delete',
      html: `<p>Remove serial ${data.sd_serial_no} from this Sales Order?</p><p>The change is saved when you click Save.</p>`,
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d9534f'
    }).then((result: any) => {
      if (result.isConfirmed) {
        this.removeSalesOrderDetailFromList(data);
      }
    });
  }

  onDeleteSN(data: any) {
    if (data.sd_id != 0) {
      const posted = this.salesOrder.so_posted_yn == 'Y';
      this.getSalesOrderDeleteInfo(data.sd_id, 'Line', posted, (reason: string) => {
        if (posted) {
          this.deletePostedSalesOrderDetail(data, reason);
        } else {
          this.deleteSalesOrderDetail(data, reason);
        }
      });
    } else {
      this.snackBarService.showError("No Data Found");
    }
  }

  removeSalesOrderDetailFromList(data: any) {
    this.salesOrderDetails = this.salesOrderDetails.filter(so => so.sd_serial_no !== data.sd_serial_no);
    this.serialNumbersGrid.api.applyTransaction({ remove: [data] });
    this.getTotalOfSalesOrderDetails();
    if (data.sd_serial_no === this.editingSerialNo) {
      this.clearSalesOrderDetail();
    }
  }

  openCreateFormModal(): void {
    this.clearSalesOrder();
    this.enableFormControls();
    $('#salesOrderFormModal').modal('show');
  }

  clearSalesOrder() {

    this.editDate = null;
    this.salesOrder = new SalesOrder();
    this.salesOrderDetails = [];
    this.serialNo = "";
    this.salesOrderDetail = new SalesOrderDetail();
    this.editingSerialNo = '';
    this.invoiceDateInput.value = '';
    this.setSelect2Values();
  }


  disableFormControls(): void {
    Object.keys(this.form.controls).forEach((controlName) => {
      this.form.controls[controlName].disable();
    });
  }

  enableFormControls(): void {
    Object.keys(this.form.controls).forEach((controlName) => {
      this.form.controls[controlName].enable();
    });
  }
  setSelect2Values() {

    $("#so_customer").select2().val(this.salesOrder.so_customer).trigger('change');
    $("#sd_sales_category").select2().val(this.salesOrderDetail.sd_sales_category).trigger('change');
    $("#sd_s_harddisk").select2().val(this.salesOrderDetail.sd_s_harddisk).trigger('change');
    $("#sd_s_ram_size").select2().val(this.salesOrderDetail.sd_s_ram_size).trigger('change');
    $("#sn_hard_disk_size").select2().val(this.salesOrderDetail.sd_s_harddisk_size).trigger('change');
    $("#sd_payment_mode").select2().val(this.salesOrderDetail.sd_payment_mode).trigger('change');
    $("#sd_warranty_yn").select2().val(this.salesOrderDetail.sd_warranty_yn).trigger('change');
    $("#sd_wd_duration").select2().val(this.salesOrderDetail.sd_wd_duration).trigger('change');
    $("#sd_warranty_cost").select2().val(this.salesOrderDetail.sd_warranty_cost).trigger('change');

  }
  getSerialNumberDetails() {
    if (this.salesOrderDetail.sd_serial_no !== "" && this.salesOrderDetail.sd_price != 0 && this.salesOrderDetail.sd_sales_category != 0 &&
      this.salesOrderDetail.sd_payment_mode != 0 && this.salesOrderDetail.sd_payment_mode != null &&
      ((this.salesOrderDetail.sd_warranty_yn == 'Y' && this.salesOrderDetail.sd_wd_duration != 0) || this.salesOrderDetail.sd_warranty_yn == 'N')
    ) {
      this.requestParms.serialno = this.salesOrderDetail.sd_serial_no;
      this.iserialNumbersService.getSerialNumberDetails(this.requestParms).subscribe(
        (data: SalesOrderDetail) => {
          if (data.sn_id !== 0) {
            const exists = this.salesOrderDetails.some(sd => sd.sn_serial_no === this.salesOrderDetail.sd_serial_no);
            if (exists) {
              this.snackBarService.showError("Serial Number Already Exists!!");
            } else {

              const detail = data;
              detail.sd_serial_no = this.salesOrderDetail.sd_serial_no;
              detail.sn_serial_no = this.salesOrderDetail.sd_serial_no;
              if (!isNaN(Number(this.salesOrderDetail.sd_price))) {
                detail.sd_price = parseFloat(this.salesOrderDetail.sd_price.toString());
                detail.sn_price = parseFloat(this.salesOrderDetail.sd_price.toString());
              }
              detail.sd_sales_category = this.salesOrderDetail.sd_sales_category;
              detail.sd_sales_category_name = this.salesOrderDetail.sd_sales_category_name;
              detail.sd_ref_order = this.salesOrderDetail.sd_ref_order;
              detail.sd_invoice_no = this.salesOrderDetail.sd_invoice_no;
              detail.sd_cre_by = this.currentUser.u_id;
              detail.sd_s_harddisk = this.salesOrderDetail.sd_s_harddisk;
              detail.sd_s_harddisk_name = this.salesOrderDetail.sd_s_harddisk_name;
              detail.sd_s_harddisk_size = this.salesOrderDetail.sd_s_harddisk_size;
              detail.sd_s_ram_size = this.salesOrderDetail.sd_s_ram_size;

              detail.sd_warranty_yn = this.salesOrderDetail.sd_warranty_yn;
              detail.sd_wd_duration = this.salesOrderDetail.sd_wd_duration;
              detail.sd_warranty_expiry_date = this.salesOrderDetail.sd_warranty_expiry_date;
              detail.sd_warranty_cost = this.salesOrderDetail.sd_warranty_cost;
              detail.sd_payment_mode = this.salesOrderDetail.sd_payment_mode;
              detail.sd_payment_mode_name = this.salesOrderDetail.sd_payment_mode_name;
              // detail.sd_vat_amt = this.salesOrderDetail.sd_vat_amt;
              //   detail.sd_net_amt = detail.sd_price + detail.sd_vat_amt;
              //   detail.sd_is_vat_inclusive = this.salesOrderDetail.sd_is_vat_inclusive;
              this.salesOrderDetails.push(detail);
              this.getTotalOfSalesOrderDetails();
              this.serialNumbersGrid.api.applyTransaction({ add: [detail] });
              this.serialNumbersGrid.api.autoSizeAllColumns();
              this.snackBarService.showSuccess("Row Added");

            }

          } else {
            this.snackBarService.showError("Serial Number Not Found!!");
          }
          this.salesOrderDetail.sd_serial_no = "";
          this.salesOrderDetail.sd_price = 0.0;
          //  this.salesOrderDetail.sd_vat_amt = 0.0;
          this.sd_price = 0.0;
          this.serialNoInput.nativeElement.focus();

        },
        (error: any) => {
          if (error.status !== 401) {
            this.ierrorLog.createLog(this.pageLink, 'getSerialNumberDetails', error.message, this.currentUser.u_id);
          }
        }
      );
    } else {
      this.snackBarService.showError("Please Enter The Details !!!");
    }
  }

  onInvoiceDateChange(date: Date | null) {
    if (!date) {
      this.editDate = null;
      this.salesOrder.so_invoice_date = '';
      return;
    }

    this.editDate = date;

    const yyyy = date.getFullYear();
    const mm = String(date.getMonth() + 1).padStart(2, '0');
    const dd = String(date.getDate()).padStart(2, '0');

    this.salesOrder.so_invoice_date = `${yyyy}-${mm}-${dd}`;
    this.findWarrantyExpireDate();
    this.salesOrderDetails.forEach(line => this.setWarrantyExpiryDate(line));
  }


  toSqlDate(date: Date): string {
    const yyyy = date.getFullYear();
    const mm = String(date.getMonth() + 1).padStart(2, '0');
    const dd = String(date.getDate()).padStart(2, '0');
    return `${yyyy}-${mm}-${dd}`;   // SQL perfect format
  }

  createOrUpdateSalesOrder() {
    if (this.salesOrder.so_customer != 0 && this.salesOrder.so_invoice_date != '') {
      if (this.salesOrderDetails.length > 0) {
        this.salesOrder.so_cre_by = this.currentUser.u_id;
        this.salesOrder.so_posted_date = new Date().toLocaleDateString('en-CA');
        this.salesOrder.so_prod_details = JSON.stringify(this.salesOrderDetails);
        this.isalesOrderService.createOrUpdateSalesOrder(this.salesOrder).subscribe(
          (data: DbResult) => {
            if (data.message === "Success") {
              this.snackBarService.showSuccess(this.salesOrder.so_id ? "Successfully Updated" : "Successfully Created");
              this.isalesOrderService.refreshSalesOrders();
              this.clearSalesOrder();
              this.closeModal();
            } else {
              this.snackBarService.showError(data.message);
            }
          },
          (error: any) => {
            if (error.status !== 401) {
              this.ierrorLog.createLog(this.pageLink, 'createOrUpdateSalesOrder', error.message, this.currentUser.u_id);
            }
          }
        );
      }
      else {
        this.snackBarService.showError("Details Cannot be Empty !!");
      }
    } else {
      this.snackBarService.showError("Please enter All Data ");
    }
  }

  closeModal() {
    this.clearSalesOrder();
    $('#salesOrderFormModal').modal("hide");
  }

  OnCustomerChange(customer: number) { this.salesOrder.so_customer = customer }
  onRamSizeChange(ramSize: any) { this.salesOrderDetail.sd_s_ram_size = Number(ramSize) || 0; }

  onSalesCategoryChange(salesCategory: number) {
    this.salesOrderDetail.sd_sales_category = salesCategory;
    // alert(salesCategory);
    const tempSalesCategory = this.salesCategories.find(sc => sc.md_id == salesCategory);

    if (tempSalesCategory) {
      this.salesOrderDetail.sd_sales_category = tempSalesCategory.md_id;
      this.salesOrderDetail.sd_sales_category_name = tempSalesCategory.md_name;
    }
    this.findWarrantyExpireDate();
  }

  OnHarddiskChange(hardisk: any) {
    this.salesOrderDetail.sd_s_harddisk = hardisk;
    const selectedHardDisk = this.hardDiskTypes.find(p => p.md_id == hardisk);
    if (selectedHardDisk) {
      this.salesOrderDetail.sd_s_harddisk = selectedHardDisk.md_id;
      this.salesOrderDetail.sd_s_harddisk_name = selectedHardDisk.md_name;
    }

  }
  OnHardDiskSizeChange(hardDiskSize: any) { this.salesOrderDetail.sd_s_harddisk_size = Number(hardDiskSize) || 0; }

  getSerialNumbersBySalesOrder(so_id: number) {
    this.salesOrderDetails = [];
    this.iserialNumbersService.getSerialNumbersBySalesOrder(so_id).subscribe(
      (data: SalesOrderDetail[]) => {
        this.salesOrderDetails = data;
        setTimeout(() => {
          this.salesOrderDetailsGrid.api.applyTransaction({});
          this.igridService.adjustGridColumnSizes(this.salesOrderDetailsGrid.api);
          this.serialNumbersGrid.api.autoSizeAllColumns();
        }, 500);
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSerialNumbersBySalesOrder', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  async downloadExcelFormat() {
    const workbook = new ExcelJS.Workbook();
    
    // Create SalesOrderUpload sheet first
    const sheet = workbook.addWorksheet('SalesOrderUpload');
    
    // Create MasterData sheet second
    const mdSheet = workbook.addWorksheet('MasterData');

    const salesCategories = this.salesCategories.map(x => x.md_name).filter(x => x);
    const hdTypes = this.hardDiskTypes.map(x => x.md_name).filter(x => x);
    const hdSizes = this.hardDiskSizes.map(x => x.md_name).filter(x => x);
    const ramSizes = this.ramSizes.map(x => x.md_name).filter(x => x);
    const warrantyDurations = this.warrantyDuraions.map(x => x.md_name).filter(x => x);
    const warrantyAmounts = this.warrantyAmounts.map(x => x.md_name).filter(x => x);
    const paymentModes = this.paymentModes.map(x => x.md_name).filter(x => x);

    const addListToColWithHeader = (header: string, list: any[], colIndex: number) => {
      // Add Header
      const headerCell = mdSheet.getCell(1, colIndex);
      headerCell.value = header;
      headerCell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF808080' } };
      headerCell.font = { color: { argb: 'FFFFFFFF' }, bold: true };
      
      if (!list || list.length === 0) return null;
      
      // Add List starting from row 2
      list.forEach((val, i) => {
        mdSheet.getCell(i + 2, colIndex).value = val;
      });
      
      const colLetter = String.fromCharCode(64 + colIndex);
      return `MasterData!$${colLetter}$2:$${colLetter}$${list.length + 1}`;
    };

    const scRange = addListToColWithHeader('Sales Category', salesCategories, 1);
    const hdTypesRange = addListToColWithHeader('Hard Disk Type', hdTypes, 2);
    const hdSizesRange = addListToColWithHeader('Hard Disk Size', hdSizes, 3);
    const ramSizesRange = addListToColWithHeader('RAM Size', ramSizes, 4);
    const wdRange = addListToColWithHeader('Warranty Duration', warrantyDurations, 5);
    const waRange = addListToColWithHeader('Warranty Amount', warrantyAmounts, 6);
    const pmRange = addListToColWithHeader('Payment Mode', paymentModes, 7);
    const ynRange = '"Y,N"'; 
    
    sheet.columns = [
      { header: 'SerialNo', key: 'SerialNo', width: 25 },
      { header: 'OrderNumber', key: 'OrderNumber', width: 20 },
      { header: 'SalesCategory', key: 'SalesCategory', width: 20 },
      { header: 'InvoiceNumber', key: 'InvoiceNumber', width: 20 },
      { header: 'SoldHardDisk', key: 'SoldHardDisk', width: 15 },
      { header: 'SoldHardDiskSize', key: 'SoldHardDiskSize', width: 15 },
      { header: 'SoldRamSize', key: 'SoldRamSize', width: 15 },
      { header: 'SellingPrice', key: 'SellingPrice', width: 15 },
      { header: 'IsWarrantyExtended', key: 'IsWarrantyExtended', width: 20 },
      { header: 'WarrantyDurtion', key: 'WarrantyDurtion', width: 15 },
      { header: 'WarrantyCost', key: 'WarrantyCost', width: 15 },
      { header: 'PaymentMode', key: 'PaymentMode', width: 20 }
    ];

    sheet.getRow(1).eachCell((cell) => {
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF808080' } };
      cell.font = { color: { argb: 'FFFFFFFF' }, bold: true };
    });

    for (let i = 2; i <= 1000; i++) {
      if (scRange) sheet.getCell(`C${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [scRange] };
      if (hdTypesRange) sheet.getCell(`E${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [hdTypesRange] };
      if (hdSizesRange) sheet.getCell(`F${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [hdSizesRange] };
      if (ramSizesRange) sheet.getCell(`G${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [ramSizesRange] };
      sheet.getCell(`I${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [ynRange] };
      if (wdRange) sheet.getCell(`J${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [wdRange] };
      if (waRange) sheet.getCell(`K${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [waRange] };
      if (pmRange) sheet.getCell(`L${i}`).dataValidation = { type: 'list', allowBlank: true, formulae: [pmRange] };
    }

    const buffer = await workbook.xlsx.writeBuffer();
    saveAs(new Blob([buffer]), 'SalesOrderUploadFormat.xlsx');
  }

  onFileChange(event: any) {
    if (this.salesOrder.so_invoice_date != '') {
      const file = event.target.files[0];
      if (file) {
        try {
          this.iexcelService.readExcelFile(file).then(data => {
            this.requestParms = new RequestParms();
            this.requestParms.details = JSON.stringify(data);
            this.requestParms.dateRange = this.salesOrder.so_invoice_date;
            this.isalesOrderService.convertExcelDataToSalesOrderDetails(this.requestParms).subscribe(
              (data: SalesOrderDetail[]) => {
                if (this.salesOrder.so_id) {
                  const newLines = data.filter(d => !this.salesOrderDetails.some(sd => sd.sd_serial_no === d.sd_serial_no));
                  this.salesOrderDetails = [...this.salesOrderDetails, ...newLines];
                } else {
                  this.salesOrderDetails = data;
                }
                this.getTotalOfSalesOrderDetails();
                this.fileName = file.fileName;
                this.igridService.resizeGridColumns(this.salesOrderDetailsGrid.api);
                this.getTotalOfSalesOrderDetails();
                this.clearFile();
              },
              (error: any) => {
                this.ierrorLog.createLog(this.pageLink, 'onFileChange', error.message, this.currentUser.u_id);
                this.clearFile();
              }
            );

          }).catch(error => {
            this.ierrorLog.createLog(this.pageLink, 'onFileChange', error.message, this.currentUser.u_id);
            this.clearFile();
          });
        } catch (generalError: unknown) {
          const errorMessage = generalError instanceof Error
            ? generalError.message
            : 'An unexpected error occurred.';
          this.ierrorLog.createLog(this.pageLink, 'onFileChange', errorMessage, this.currentUser.u_id);
          this.clearFile();
        }
      }
    } else {
      this.snackBarService.showError("Please enter Invoice Date");
      this.clearFile();
    }
  }

  clearFile(): void {
    const input = document.getElementById('excelUpload') as HTMLInputElement;
    input.value = ''; // Clears the file input
    this.fileName = ''; // Clears the displayed file name
  }


  setWarrantyExpiryDate(line: SalesOrderDetail) {
    if (!this.salesOrder.so_invoice_date) return;
    this.isalesCategoryService.getSalesCategory(line.sd_sales_category).subscribe(
      (data: SalesCategory) => {
        const freeMonths = data.sc_id ? data.sc_free_warranty : 3;
        const date = new Date(this.salesOrder.so_invoice_date);
        date.setMonth(date.getMonth() + freeMonths + (Number(line.sd_wd_duration) || 0));
        line.sd_warranty_expiry_date = this.toSqlDate(date);
        this.serialNumbersGrid.api.refreshCells({ force: true });
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesCategory', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  getTotalOfSalesOrderDetails() {
    this.salesOrder.so_qty = this.salesOrderDetails.length;
    this.salesPrice = parseFloat(
      this.salesOrderDetails
        .reduce((sum, sd) => sum + parseFloat(sd.sd_price.toString()), 0)
        .toFixed(2)
    );
    const vats = this.icommonService.calculateVat(this.salesOrder.so_vat_amt_type, this.salesPrice, this.vatRate);
    this.salesOrder.so_vat_amt = vats.vatAmount;
    this.salesOrder.so_sales_price = vats.salesPriceExVat;
    this.salesOrder.so_total_price = vats.totalPrice;
  }

  OnCustomerParmChange(customer: any) {
    this.salesOrderParms.customer = customer;
    this.getSalesOrders();

  }

  onTaxTypeChange(isInclusive: boolean) {

    // this.salesOrderDetail.sd_is_vat_inclusive = isInclusive;
    //  this.getVatAmount();
  }

  OnWarrantyYNChange(flag: string) {

    this.salesOrderDetail.sd_warranty_yn = flag;
    if (this.loadingDetail) return;
    if (flag != 'Y') {
      this.salesOrderDetail.sd_wd_duration = 0;
      this.salesOrderDetail.sd_warranty_cost = 0;
      $("#sd_wd_duration").val(0).trigger('change.select2');
      $("#sd_warranty_cost").val(0).trigger('change.select2');
    }
    this.findWarrantyExpireDate();

  }

  onSoTaxTypeChange() {
    this.getTotalOfSalesOrderDetails();
  }

  onWarrantyDurationChange(wd_duraion: any) {
    this.salesOrderDetail.sd_wd_duration = Number(wd_duraion) || 0;
    if (this.loadingDetail) return;
    this.getWarrantyCostByMonthAndDate();
    this.findWarrantyExpireDate();
  }

  onWarrantyCostChange(amount: any) {
    this.salesOrderDetail.sd_warranty_cost = Number(amount);
  }


  /* getVatAmount() {
     if (this.salesOrderDetail.sd_is_vat_inclusive === true) {
       const vatAmount = (this.sd_price * this.vatRate) / (100 + this.vatRate);
 
       this.salesOrderDetail.sd_vat_amt = parseFloat(vatAmount.toFixed(2));
       const sale_price = this.sd_price - vatAmount;
       this.salesOrderDetail.sd_price = parseFloat(sale_price.toFixed(2));
     } else {
       this.salesOrderDetail.sd_price = this.sd_price;
       const vatAmount = this.sd_price * (this.vatRate / 100);
       this.salesOrderDetail.sd_vat_amt = parseFloat(vatAmount.toFixed(2));
     }
   }
  */
  adjustGridColumnSizes() {
    const allColumnIds: string[] = [];

    // Use getColumns() to retrieve all columns
    const columnApi = this.salesOrderDetailsGrid.api;

    columnApi.getColumns()?.forEach((column: any) => {
      allColumnIds.push(column.getId());
    });

    columnApi.autoSizeColumns(allColumnIds);
  }
  navigateTo(moveto: string) {
    this.router.navigate(['/' + moveto]);
  }

  findWarrantyExpireDate() {
    if (!this.salesOrder?.so_invoice_date) {
      this.salesOrderDetail.sd_warranty_expiry_date = '';
      return;
    }
    const detail = this.salesOrderDetail;
    this.isalesCategoryService.getSalesCategory(detail.sd_sales_category).subscribe(
      (data: SalesCategory) => {
        this.salesCategory = data;
        this.baseMonths = data.sc_id ? data.sc_free_warranty : 3;
        const invoiceDate = new Date(this.salesOrder.so_invoice_date);
        invoiceDate.setMonth(invoiceDate.getMonth() + this.baseMonths + (Number(detail.sd_wd_duration) || 0));
        detail.sd_warranty_expiry_date = this.toSqlDate(invoiceDate);
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesCategory', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  getWarrantyCostByMonthAndDate() {
    this.requestParms.id = this.salesOrderDetail.sd_wd_duration;
    this.requestParms.dateRange = this.salesOrder.so_invoice_date;
    this.iwarrantyService.getWarrantyCostByMonthAndDate(this.requestParms).subscribe(
      (data: WarrantyCost) => {
        this.warrantyCost = data;
        this.salesOrderDetail.sd_warranty_cost = this.warrantyCost.wc_cost ?? 0;
        $("#sd_warranty_cost").val(this.salesOrderDetail.sd_warranty_cost).trigger('change.select2');
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getWarrantyCostByMonth', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  getSalesCategory() {
    const id = this.salesOrderDetail.sd_sales_category;
    this.isalesCategoryService.getSalesCategory(id).subscribe(
      (data: SalesCategory) => {
        this.salesCategory = data;
        this.baseMonths = data.sc_free_warranty;
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesCategory', error.message, this.currentUser.u_id);
        }
      }
    );
  }


  onPaymentModeChange(modeId: any) {
    const mode = this.paymentModes.find(m => m.md_id == modeId);
    if (mode) {
      this.salesOrderDetail.sd_payment_mode = mode.md_id;
      this.salesOrderDetail.sd_payment_mode_name = mode.md_name;
    } else {
      this.salesOrderDetail.sd_payment_mode = 0;
      this.salesOrderDetail.sd_payment_mode_name = '';
    }
  }

  checkOptionAllocatedByValue(option: string): void {
    const optionParms = new RequestParms();
    optionParms.type = option;
    optionParms.user = this.currentUser.u_id;
    this.imenuService.checkOptionAllocatedByValue(optionParms).subscribe(
      (data: Menu) => {
        if (data.m_id > 0) {
          this.canDeleteSale = true;
          this.rowSelection = { mode: 'multiRow', headerCheckbox: false, isRowSelectable: (node: any) => this.canDeleteOrder(node.data) };
          this.salesOrdersGrid?.api?.refreshCells({ force: true });
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'checkOptionAllocatedByValue', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  getSalesOrderDeleteInfo(id: number, type: string, askReason: boolean, onConfirm: (reason: string) => void) {
    const requestParms = new RequestParms();
    requestParms.id = id;
    requestParms.type = type;
    requestParms.user = this.currentUser.u_id;
    this.isalesOrderService.getSalesOrderDeleteInfo(requestParms).subscribe(
      (info: any[]) => {
        this.confirmDelete(info, askReason, onConfirm);
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSalesOrderDeleteInfo', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  confirmDelete(info: any[], askReason: boolean, onConfirm: (reason: string) => void) {
    const denied = info.filter(x => x.di_type === 'Denied');
    if (denied.length > 0) {
      Swal.fire({ icon: 'error', title: 'Can\'t delete', html: this.buildList(denied) });
      return;
    }

    const reasonInput = askReason ? {
      input: 'textarea' as const,
      inputLabel: 'Reason',
      inputAttributes: { maxlength: '500' },
      inputValidator: (value: string) => (!value || value.trim() === '') ? 'Please enter the reason' : null
    } : {};

    Swal.fire({
      icon: 'warning',
      title: 'Delete',
      html: this.buildList(info) + '<p>Do you want to continue?</p>',
      ...reasonInput,
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d9534f'
    }).then((result: any) => {
      if (result.isConfirmed) {
        onConfirm(askReason ? result.value.trim() : 'Unposted delete');
      }
    });
  }

  deleteSalesOrder(data: any, reason: string) {
    const requestParms = new RequestParms();
    requestParms.id = data.so_id;
    requestParms.user = this.currentUser.u_id;
    requestParms.remarks = reason;
    this.isalesOrderService.deleteSalesOrder(requestParms).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          this.salesOrders = this.salesOrders.filter(so => so.so_id !== data.so_id);
          this.salesOrdersGrid.api.applyTransaction({});
          this.snackBarService.showSuccess("Successfully Removed");
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'deleteSalesOrder', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  deleteSalesOrderDetail(data: any, reason: string) {
    const requestParms = new RequestParms();
    requestParms.id = data.sd_id;
    requestParms.user = this.currentUser.u_id;
    requestParms.remarks = reason;
    this.isalesOrderService.deleteSalesOrderDetail(requestParms).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          this.removeSalesOrderDetailRow(data);
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'deleteSalesOrderDetail', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  deletePostedSalesOrderDetail(data: any, reason: string) {
    const requestParms = new RequestParms();
    requestParms.id = data.sd_id;
    requestParms.user = this.currentUser.u_id;
    requestParms.remarks = reason;
    this.isalesOrderService.deletePostedSalesOrderDetail(requestParms).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          this.removeSalesOrderDetailRow(data);
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'deletePostedSalesOrderDetail', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  removeSalesOrderDetailRow(data: any) {
    this.salesOrderDetails = this.salesOrderDetails.filter(so => so.sd_id !== data.sd_id);
    if (this.salesOrderDetailsGrid && this.salesOrderDetailsGrid.api) {
      this.salesOrderDetailsGrid.api.applyTransaction({ remove: [data] });
    }
    this.getTotalOfSalesOrderDetails();
    this.isalesOrderService.refreshSalesOrders();
    this.snackBarService.showSuccess("Successfully Deleted");
  }

  onEditSOD(data: any) {
    this.loadingDetail = true;
    this.editingSerialNo = data.sd_serial_no;
    this.salesOrderDetail = Object.assign(new SalesOrderDetail(), data);
    setTimeout(() => {
      this.setSelect2Values();
      this.loadingDetail = false;
    }, 100);
  }

  updateSalesOrderDetailRow() {
    if (!isNaN(Number(this.salesOrderDetail.sd_price)) && Number(this.salesOrderDetail.sd_price) > 0 &&
      this.salesOrderDetail.sd_sales_category != 0 &&
      this.salesOrderDetail.sd_payment_mode != 0 && this.salesOrderDetail.sd_payment_mode != null &&
      ((this.salesOrderDetail.sd_warranty_yn == 'Y' && this.salesOrderDetail.sd_wd_duration != 0) || this.salesOrderDetail.sd_warranty_yn == 'N')
    ) {
      const line = this.salesOrderDetails.find(sd => sd.sd_serial_no === this.editingSerialNo);
      if (line) {
        line.sd_price = parseFloat(this.salesOrderDetail.sd_price.toString());
        line.sn_price = line.sd_price;
        line.sd_sales_category = this.salesOrderDetail.sd_sales_category;
        line.sd_sales_category_name = this.salesOrderDetail.sd_sales_category_name;
        line.sd_ref_order = this.salesOrderDetail.sd_ref_order;
        line.sd_invoice_no = this.salesOrderDetail.sd_invoice_no;
        line.sd_s_harddisk = this.salesOrderDetail.sd_s_harddisk;
        line.sd_s_harddisk_name = this.salesOrderDetail.sd_s_harddisk_name;
        line.sd_s_harddisk_size = this.salesOrderDetail.sd_s_harddisk_size;
        line.sd_s_ram_size = this.salesOrderDetail.sd_s_ram_size;
        line.sd_warranty_yn = this.salesOrderDetail.sd_warranty_yn;
        line.sd_wd_duration = this.salesOrderDetail.sd_wd_duration;
        line.sd_warranty_expiry_date = this.salesOrderDetail.sd_warranty_expiry_date;
        line.sd_warranty_cost = this.salesOrderDetail.sd_warranty_cost;
        line.sd_payment_mode = this.salesOrderDetail.sd_payment_mode;
        line.sd_payment_mode_name = this.salesOrderDetail.sd_payment_mode_name;
        this.getTotalOfSalesOrderDetails();
        this.serialNumbersGrid.api.refreshCells({ force: true });
        this.snackBarService.showSuccess("Row Updated");
      }
      this.clearSalesOrderDetail();
    } else {
      this.snackBarService.showError("Please Enter The Details !!!");
    }
  }

  clearSalesOrderDetail() {
    this.editingSerialNo = '';
    this.salesOrderDetail = new SalesOrderDetail();
    this.setSelect2Values();
  }

  canDeleteOrder(data: any): boolean {
    if (!data) return false;
    return data.so_posted_yn != 'Y' || this.canDeleteSale;
  }

  onSelectionChanged(event: any) {
    this.selectedCount = this.salesOrdersGrid.api.getSelectedRows().length;
    this.toggleDeleteColumn();
  }

  toggleDeleteColumn() {
    if (this.salesOrdersGrid && this.salesOrdersGrid.api) {
      this.salesOrdersGrid.api.setColumnsVisible(['Delete'], this.selectedCount === 0);
      this.salesOrdersGrid.api.sizeColumnsToFit();
    }
  }

  onDeleteSelected() {
    const rows = this.salesOrdersGrid.api.getSelectedRows();
    if (rows.length === 0) return;

    const requestParms = new RequestParms();
    requestParms.details = rows.map((x: any) => x.so_id).join(',');
    requestParms.user = this.currentUser.u_id;
    this.isalesOrderService.getSelectedSalesOrdersDeleteInfo(requestParms).subscribe(
      (info: any[]) => {
        this.confirmDeleteSelected(rows, info);
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getSelectedSalesOrdersDeleteInfo', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  confirmDeleteSelected(rows: any[], info: any[]) {
    const deniedIds = info.filter(x => x.di_type === 'Denied').map(x => x.so_id);
    const toDelete = rows.filter(r => !deniedIds.includes(r.so_id));
    const table = this.buildTable(['Sales Order', 'Customer', 'Changes', 'Status'],
      rows.map(r => ['Sales Order ' + r.so_id, (r.so_customer_name || ''), this.changesCell(info, r.so_id, 'so_id'), this.statusCell(info, r.so_id, 'so_id')]));

    if (toDelete.length === 0) {
      Swal.fire({ icon: 'error', title: 'Can\'t delete', html: table, width: 900 });
      return;
    }

    const askReason = toDelete.some(r => r.so_posted_yn == 'Y');
    const reasonInput = askReason ? {
      input: 'textarea' as const,
      inputLabel: 'Reason',
      inputAttributes: { maxlength: '500' },
      inputValidator: (value: string) => (!value || value.trim() === '') ? 'Please enter the reason' : null
    } : {};

    Swal.fire({
      icon: 'warning',
      title: 'Delete',
      html: `<p>${toDelete.length} of ${rows.length} Sales Order(s) will be deleted.</p>` + table,
      width: 900,
      ...reasonInput,
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d9534f'
    }).then((result: any) => {
      if (result.isConfirmed) {
        this.deleteSelectedSalesOrders(toDelete, askReason ? result.value.trim() : 'Unposted delete');
      }
    });
  }

  deleteSelectedSalesOrders(rows: any[], reason: string) {
    const requestParms = new RequestParms();
    requestParms.details = rows.map(r => r.so_id).join(',');
    requestParms.user = this.currentUser.u_id;
    requestParms.remarks = reason;
    this.isalesOrderService.deleteSelectedSalesOrders(requestParms).subscribe(
      (results: any[]) => {
        const deletedIds = results.filter(r => r.message === 'Success').map(r => r.id);
        const failed = results.filter(r => r.message !== 'Success');
        this.salesOrders = this.salesOrders.filter(so => !deletedIds.includes(so.so_id));
        this.salesOrdersGrid.api.applyTransaction({});
        this.selectedCount = 0;
        this.toggleDeleteColumn();
        if (failed.length === 0) {
          this.snackBarService.showSuccess(`${deletedIds.length} deleted successfully`);
        } else {
          const tableRows = failed.map(f => {
            const r = rows.find(x => x.so_id === f.id);
            return [r ? 'Sales Order ' + r.so_id : String(f.id), r ? (r.so_customer_name || '') : '', `<span style="color:#c0392b;">${f.message}</span>`];
          });
          Swal.fire({
            icon: 'warning',
            title: 'Delete',
            html: `<p>${deletedIds.length} deleted, ${failed.length} not deleted.</p>`
              + this.buildTable(['Sales Order', 'Customer', 'Result'], tableRows),
            width: 900
          });
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'deleteSelectedSalesOrders', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  buildTable(headers: string[], rows: string[][]): string {
    const cellStyle = (i: number) => i < 2 ? 'white-space: nowrap;' : 'min-width: 120px;';
    const head = headers.map((h, i) => `<th style="${cellStyle(i)}">${h}</th>`).join('');
    const body = rows.map(r => '<tr>' + r.map((c, i) => `<td style="${cellStyle(i)} vertical-align: top;">${c}</td>`).join('') + '</tr>').join('');
    return '<div style="max-height: 300px; overflow: auto;">'
      + '<table class="table table-sm table-bordered" style="font-size: 13px; text-align: left; width: 100%; line-height: 1.4;">'
      + `<thead><tr>${head}</tr></thead><tbody>${body}</tbody></table></div>`;
  }

  buildList(info: any[]): string {
    const items = info.map(x => x.di_type === 'Warning'
      ? `<li style="color:#c0392b;">${x.di_text}</li>`
      : `<li>${x.di_text}</li>`).join('');
    return `<ul style="text-align: left; font-size: 14px; padding-left: 20px;">${items}</ul>`;
  }

  changesCell(info: any[], id: number, idField: string): string {
    return info.filter(x => x[idField] === id && x.di_type !== 'Denied')
      .map(x => x.di_type === 'Warning' ? `<span style="color:#c0392b;">${x.di_text}</span>` : x.di_text)
      .join('<br>');
  }

  statusCell(info: any[], id: number, idField: string): string {
    const denied = info.filter(x => x[idField] === id && x.di_type === 'Denied').map(x => x.di_text);
    return denied.length > 0
      ? `<span style="color:#c0392b;">${denied.join(' ')}</span>`
      : '<span style="color:#28a745;">Ready</span>';
  }

}