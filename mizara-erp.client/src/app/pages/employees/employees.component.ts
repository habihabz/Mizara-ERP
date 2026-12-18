import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { Subscription } from 'rxjs';
import { ColDef, DomLayoutType, GridReadyEvent, ModelUpdatedEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format } from 'date-fns';
import Swal from 'sweetalert2';
import { Employee } from '../../models/employee.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { MasterData } from '../../models/master.data.model';
import { RequestParms } from '../../models/requestParms';
import { Shop } from '../../models/shop.model';
import { CountryCode } from '../../models/country.code.model';
import { IuserService } from '../../services/iuser.service';
import { IEmployeeService } from '../../services/iemployee.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { IMasterDataService } from '../../services/imaster.data.service';
import { IShopService } from '../../services/ishop.service';
import { ICountryCodeSerivice } from '../../services/icountry.code.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ActionRendererComponent } from '../../directives/action.renderer';
declare var $: any;

@Component({
  selector: 'app-employees',
  templateUrl: './employees.component.html',
  styleUrls: ['./employees.component.css']
})
export class EmployeesComponent implements OnInit, OnDestroy {
  pageLink: string = 'employees';
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';

  allEmployees: Employee[] = [];
  employees: Employee[] = [];
  employee: Employee = new Employee();
  statusFilter: string = 'Y';

  designations: MasterData[] = [];
  shops: Shop[] = [];
  users: User[] = [];
  countrycodes: CountryCode[] = [];

  currentUser: User = new User();
  subscription: Subscription = new Subscription();

  @ViewChild('employeeGrid') employeeGrid!: AgGridAngular;

  constructor(private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private imasterDataService: IMasterDataService,
    private ishopService: IShopService,
    private icountrycodeService: ICountryCodeSerivice,
    private iemployeeService: IEmployeeService) {

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Code", field: "e_code", pinned: 'left' },
    { headerName: "Name", field: "e_name", pinned: 'left' },
    { headerName: "Designation", field: "e_designation_name" },
    { headerName: "Shop", field: "e_shop_name" },
    { headerName: "Also works at", field: "e_other_shop_names" },
    {
      headerName: "Phone",
      valueGetter: (params) => (params.data.e_country_code || '') + (params.data.e_phone || '')
    },
    {
      headerName: "Home Phone",
      valueGetter: (params) => (params.data.e_home_country_code || '') + (params.data.e_home_phone || '')
    },
    { headerName: "Email", field: "e_email" },
    { headerName: "Nationality", field: "e_nationality" },
    { headerName: "Joining Date", field: "e_join_date", valueFormatter: (p) => this.formatDate(p.value) },
    // Aadhaar is masked in the grid/export; the full number is only in the edit form
    { headerName: "Aadhaar No", field: "e_aadhaar_no", valueFormatter: (p) => p.value ? 'XXXX XXXX ' + String(p.value).slice(-4) : '' },
    { headerName: "Pay Type", field: "e_pay_type" },
    { headerName: "Login User", field: "e_user_name" },
    { headerName: "Status", field: "e_active_yn", valueFormatter: (p) => p.value === 'Y' ? 'Active' : 'Inactive' },
    { headerName: "Created By", field: "e_cre_by_name" },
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
  ];

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };
  defaultColDef = {
    sortable: true,
    filter: true
  };

  ngOnInit(): void {
    this.loadEmployees();
    this.subscription.add(
      this.iemployeeService.refreshEmployees$.subscribe(() => this.loadEmployees())
    );

    const parms = new RequestParms();
    parms.type = 'Designation';
    this.imasterDataService.getMasterDatasByType(parms).subscribe(
      (data: MasterData[]) => this.designations = data,
      (error: any) => this.log('getMasterDatasByType', error)
    );
    this.ishopService.getShops().subscribe(
      (data: Shop[]) => this.shops = data.filter(s => s.s_active_yn === 'Y'),
      (error: any) => this.log('getShops', error)
    );
    this.iuserService.getUsers().subscribe(
      (data: User[]) => this.users = data,
      (error: any) => this.log('getUsers', error)
    );
    this.icountrycodeService.getCountryCodes().subscribe(
      (data: CountryCode[]) => this.countrycodes = data,
      (error: any) => this.log('getCountryCodes', error)
    );
  }

  ngOnDestroy(): void {
    this.subscription.unsubscribe();
  }

  loadEmployees(): void {
    this.iemployeeService.getEmployees().subscribe(
      (data: Employee[]) => {
        this.allEmployees = data;
        this.applyStatusFilter();
      },
      (error: any) => this.log('getEmployees', error)
    );
  }

  applyStatusFilter(): void {
    this.employees = this.statusFilter === 'All'
      ? this.allEmployees
      : this.allEmployees.filter(e => e.e_active_yn === this.statusFilter);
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

  createEmployee(): void {
    this.employee = new Employee();
    this.setSelect2Values();
    $('#employeeFormModal').modal('show');
  }

  onEdit(data: any) {
    this.iemployeeService.getEmployee(data.e_id).subscribe(
      (emp: Employee) => {
        // <input type="date"> needs yyyy-MM-dd
        emp.e_join_date = this.toInputDate(emp.e_join_date);
        emp.e_passport_expiry = this.toInputDate(emp.e_passport_expiry);
        emp.e_visa_expiry = this.toInputDate(emp.e_visa_expiry);
        emp.e_designation = emp.e_designation || 0;
        emp.e_shop = emp.e_shop || 0;
        emp.e_user = emp.e_user || 0;
        this.employee = emp;
        this.setSelect2Values();
        $('#employeeFormModal').modal('show');
      },
      (error: any) => this.log('getEmployee', error)
    );
  }

  onDelete(data: any) {
    Swal.fire({
      title: 'Delete employee?',
      text: `${data.e_code} - ${data.e_name} will be removed permanently. To keep history, set the status to Inactive instead.`,
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.iemployeeService.deleteEmployee(data.e_id).subscribe(
        (result: DbResult) => {
          if (result.message === "Success") {
            this.snackBarService.showSuccess("Successfully Removed");
            this.iemployeeService.refreshEmployees();
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('deleteEmployee', error)
      );
    });
  }

  createOrUpdateEmployee(): void {
    const e = this.employee;
    if (!e.e_name?.trim() || !e.e_designation || !e.e_shop) {
      this.snackBarService.showError("Please enter Name, Designation and Shop");
      return;
    }
    if (e.e_phone && (!e.e_country_code || e.e_country_code === '0')) {
      this.snackBarService.showError("Please select the phone country code");
      return;
    }
    if (e.e_home_phone && (!e.e_home_country_code || e.e_home_country_code === '0')) {
      this.snackBarService.showError("Please select the home phone country code");
      return;
    }
    if (e.e_aadhaar_no && !/^\d{12}$/.test(e.e_aadhaar_no.replace(/[\s-]/g, ''))) {
      this.snackBarService.showError("Aadhaar number must be 12 digits");
      return;
    }
    if (e.e_salary != null && (e.e_salary as any) !== '' && e.e_salary < 0) {
      this.snackBarService.showError(e.e_pay_type === 'Fixed' ? "Salary cannot be negative" : "Rate cannot be negative");
      return;
    }
    if (e.e_email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e.e_email)) {
      this.snackBarService.showError("Please enter a valid email");
      return;
    }

    e.e_other_shops = this.otherShopIds().join(',');
    e.e_cre_by = this.currentUser.u_id;
    this.iemployeeService.createOrUpdateEmployee(e).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {
          this.snackBarService.showSuccess(e.e_id ? "Successfully Updated" : "Successfully Created");
          this.iemployeeService.refreshEmployees();
          this.employee = new Employee();
          this.setSelect2Values();
          $('#employeeFormModal').modal('hide');
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => this.log('createOrUpdateEmployee', error)
    );
  }

  onDesignationChange(value: any) { this.employee.e_designation = +value || 0; }
  onShopChange(value: any) {
    this.employee.e_shop = +value || 0;
    this.applyShopDefaults();
  }

  /** New staff: fill the phone country codes and nationality from the shop settings when they are still empty. */
  private applyShopDefaults() {
    if (this.employee.e_id) return;
    const s = this.shops.find(x => x.s_id === this.employee.e_shop);
    if (!s) return;
    const e = this.employee;
    if (!e.e_nationality && s.s_nationality) e.e_nationality = s.s_nationality;
    let codes = false;
    if ((!e.e_country_code || e.e_country_code === '0') && s.s_country_code) { e.e_country_code = s.s_country_code; codes = true; }
    if ((!e.e_home_country_code || e.e_home_country_code === '0') && s.s_country_code) { e.e_home_country_code = s.s_country_code; codes = true; }
    if (codes) setTimeout(() => {
      $("#e_country_code").val(e.e_country_code).trigger('change');
      $("#e_home_country_code").val(e.e_home_country_code).trigger('change');
    });
  }

  /** Other shops (besides the home shop) the staff member may start their day at — comma separated ids. */
  private otherShopIds(): number[] {
    return (this.employee.e_other_shops || '').split(',').map(x => +x).filter(x => x > 0 && x !== this.employee.e_shop);
  }
  hasOtherShop(id: number): boolean { return this.otherShopIds().includes(id); }
  toggleOtherShop(id: number) {
    const ids = this.otherShopIds();
    const next = ids.includes(id) ? ids.filter(x => x !== id) : [...ids, id];
    this.employee.e_other_shops = next.join(',');
  }
  onUserChange(value: any) { this.employee.e_user = +value || 0; }
  onCountryCodeChange(value: string) { this.employee.e_country_code = value === '0' ? '' : value; }
  onHomeCountryCodeChange(value: string) { this.employee.e_home_country_code = value === '0' ? '' : value; }

  setSelect2Values() {
    $("#e_designation").val(this.employee.e_designation).trigger('change');
    $("#e_shop").val(this.employee.e_shop).trigger('change');
    $("#e_user").val(this.employee.e_user).trigger('change');
    $("#e_country_code").val(this.employee.e_country_code || '0').trigger('change');
    $("#e_home_country_code").val(this.employee.e_home_country_code || '0').trigger('change');
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.employeeGrid.api.sizeColumnsToFit(), 100);
  }

  onGridModelUpdated(event: ModelUpdatedEvent) {
    this.employeeGrid.api.autoSizeAllColumns();
  }

  onExport() {
    if (this.employeeGrid.api) {
      this.employeeGrid.api.exportDataAsCsv({ fileName: 'employees.csv' });
    } else {
      this.snackBarService.showError("Grid Not Found");
    }
  }

  /** Red = expired, orange = expires within 30 days. */
  private expiryStyle(value: any): any {
    if (!value) return null;
    const days = (new Date(value).getTime() - new Date().setHours(0, 0, 0, 0)) / 86400000;
    if (days < 0) return { backgroundColor: '#f8d7da', color: '#721c24', fontWeight: 'bold' };
    if (days <= 30) return { backgroundColor: '#fff3cd', color: '#856404', fontWeight: 'bold' };
    return null;
  }

  private formatDate(value: any): string {
    return value ? format(new Date(value), 'yyyy-MM-dd') : '';
  }

  private toInputDate(value: any): string | null {
    return value ? String(value).substring(0, 10) : null;
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
