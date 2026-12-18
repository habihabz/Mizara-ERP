import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Customer } from '../../models/customer.model'; // Updated import
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { Subject, Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { ICustomerService } from '../../services/icustomer.service'; // Updated import
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent, ModelUpdatedEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { SnackBarService } from '../../services/isnackbar.service';
import { GridService } from '../../services/igrid.service';
import { MasterData } from '../../models/master.data.model';
import { RequestParms } from '../../models/requestParms';
import { IMasterDataService } from '../../services/imaster.data.service';
import { format } from 'date-fns';
import { ICountryCodeSerivice } from '../../services/icountry.code.service';
import { CountryCode } from '../../models/country.code.model';
declare var $: any;

@Component({
  selector: 'app-customers', // Updated selector
  templateUrl: './customers.component.html', // Updated template URL
  styleUrls: ['./customers.component.css'] // Updated style URL
})
export class CustomersComponent implements OnInit {
  pageLink: string = 'customers';
  pagination = true;
  paginationPageSize5 = 5;
  paginationPageSizeSelector5 = [5, 10, 20, 50, 100];
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  customers: Customer[] = []; // Updated property name
  customer: Customer = new Customer(); // Updated property name
  countrycodes: CountryCode[] = [];
  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  subscription: Subscription = new Subscription();
  customerTypes: MasterData[] = [];
  requestParms: RequestParms = new RequestParms();

  @ViewChild('customerGrid') customerGrid!: AgGridAngular;

  constructor(private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private igridService: GridService,
    private imasterDataService: IMasterDataService,
    private icountrycodeService: ICountryCodeSerivice,
    private icustomerService: ICustomerService) { // Updated service injection

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Id", field: "c_id" },
    { headerName: "Name", field: "c_name" },
    { headerName: "Type", field: "c_type_name" },
    {
      headerName: "Phone",
      valueGetter: (params) =>
        (params.data.c_country_code || '') + (params.data.c_phone || '')
    },
    {
      headerName: "Whatsapp",
      valueGetter: (params) =>
        (params.data.c_w_country_code || '') + (params.data.c_whatsapp || '')
    },
    { headerName: "Email", field: "c_email" },
    { headerName: "Created By", field: "c_cre_by_name" },
    {
      headerName: "Created On",
      field: "c_cre_date",
      valueFormatter: (params) => {
        return format(new Date(params.value), 'yyyy-MM-dd hh:mm:ss a');
      },
    },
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
  ]

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };
  defaultColDef = {
    sortable: true,
    filter: true
  };

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => {
      this.customerGrid.api.sizeColumnsToFit();
    }, 100);
  }

  onAction(action: string, data: any) {
    switch (action) {
      case 'edit':
        this.onEdit(data);
        break;
      case 'delete':
        this.onDelete(data);
        break;
      default:
        this.snackBarService.showError("Unknown Action " + action);
    }
  }

  onEdit(data: any) {
    this.icustomerService.getCustomer(data.c_id).subscribe(
      (data: Customer) => {
        this.customer = data;
        this.setSelect2Values();
        $('#customerFormModal').modal('show');
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getCustomer', error.message, this.currentUser.u_id);
      }
    );
  }

  async onDelete(data: any) {
    if (!(await confirmDelete('customer', data.c_name))) return;
    this.icustomerService.deleteCustomer(data.c_id).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          this.customers = this.customers.filter(customer => customer.c_id !== data.c_id);
          this.icustomerService.refreshCustomers();
          this.snackBarService.showSuccess("Successfully Removed");
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'deleteCustomer', error.message, this.currentUser.u_id);
      }
    );
  }


  ngOnInit(): void {

    this.loadCustomers();
    this.getCountryCodes();
    this.subscription.add(
      this.icustomerService.refreshCustomers$.subscribe(() => {
        this.loadCustomers();
      })
    );
    this.getMasterDatasByType("CustomerType", (data) => { this.customerTypes = data; });
  }

  getMasterDatasByType(masterType: string, callback: (data: MasterData[]) => void): void {
    this.requestParms = new RequestParms();
    this.requestParms.type = masterType;
    this.imasterDataService.getMasterDatasByType(this.requestParms).subscribe(
      (data: MasterData[]) => {
        callback(data);
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getMasterDatasByType', error.message, this.currentUser.u_id);
        }
        callback([]);
      }
    );
  }


  loadCustomers(): void {
    this.icustomerService.getCustomers().subscribe(
      (data: Customer[]) => {
        this.customers = data;
        setTimeout(() => {
          this.customerGrid.api.sizeColumnsToFit();
        }, 100);
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getCustomers', error.message, this.currentUser.u_id);
      }
    );
  }
  getCountryCodes(): void {
    this.icountrycodeService.getCountryCodes().subscribe(
      (data: CountryCode[]) => {
        this.countrycodes = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getCountryCodes', error.message, this.currentUser.u_id);
      }
    );
  }
  createOrUpdateCustomer(): void {

    if (
      this.customer.c_name !== '' &&
      this.customer.c_type !== 0 &&
      (
        (this.customer.c_phone === '' &&
          (this.customer.c_country_code === '' || this.customer.c_country_code === null || this.customer.c_country_code === 'null')) ||
        (this.customer.c_phone !== '' &&
          this.customer.c_country_code !== '' &&
          this.customer.c_country_code !== 'null')
      ) &&
      (
        (this.customer.c_whatsapp === '' &&
          (this.customer.c_w_country_code === '' || this.customer.c_w_country_code === null || this.customer.c_w_country_code === 'null')) ||
        (this.customer.c_whatsapp !== '' &&
          this.customer.c_w_country_code !== '' &&
          this.customer.c_w_country_code !== 'null')
      )
    ) 
       {
      this.customer.c_cre_by = this.currentUser.u_id;
      this.icustomerService.createOrUpdateCustomer(this.customer).subscribe(
        (data: DbResult) => {
          this.dbResult = data;
          if (data.message === "Success") {
            this.snackBarService.showSuccess("Successfully Created");
            this.icustomerService.refreshCustomers();
            this.customer = new Customer();
            this.setSelect2Values();
            $('#customerFormModal').modal('hide');
          } else {
            this.snackBarService.showError(data.message);
          }
        },
        (error: any) => {
          this.ierrorLog.createLog(this.pageLink, 'createOrUpdateCustomer', error.message, this.currentUser.u_id);
        }
      );
    } else {
      
      this.snackBarService.showError("Please Enter All Data");
    }
  }


  createCustomer(): void { // Updated method name
    this.customer = new Customer(); // Updated property name
    this.setSelect2Values();
    $('#customerFormModal').modal('show'); // Updated modal ID
  }

  onCustomerTypeChange(c_type: number) {
    this.customer.c_type = c_type;
  }

  setSelect2Values() {
    $("#c_type").val(this.customer.c_type).trigger('change');
    $("#c_country_code").val(this.customer.c_country_code).trigger('change');
    $("#c_w_country_code").val(this.customer.c_w_country_code).trigger('change');
  }
  onExport() {
    if (this.customerGrid.api) {
      this.customerGrid.api.exportDataAsCsv
        ({
          fileName: 'customers.csv',
        });
    } else {
      this.snackBarService.showError("Grid Not Found");
    }
  }
  onGridModelUpdated(event: ModelUpdatedEvent) {
    this.customerGrid.api.autoSizeAllColumns();
  }

  OnCountryCodeChange(cc_code: string) {
    this.customer.c_country_code = cc_code;
  }

  OnWhatsappCountryCodeChange(cc_code: string) {
    this.customer.c_w_country_code = cc_code;
  }

}
