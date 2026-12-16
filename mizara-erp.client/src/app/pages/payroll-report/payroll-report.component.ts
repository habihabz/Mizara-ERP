import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { ColDef, DomLayoutType, GridReadyEvent, ModelUpdatedEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format, startOfMonth, endOfMonth } from 'date-fns';
import { DateRange } from '../../directives/date-range.directive';
import { PayrollReport, PayrollFilter } from '../../models/payroll-report.model';
import { Employee } from '../../models/employee.model';
import { Shop } from '../../models/shop.model';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { IPayrollReportService } from '../../services/ipayroll-report.service';
import { IEmployeeService } from '../../services/iemployee.service';
import { IShopService } from '../../services/ishop.service';
import { IErrorLogService } from '../../services/ierror.log.service';
declare var $: any;

@Component({
  selector: 'app-payroll-report',
  templateUrl: './payroll-report.component.html',
  styleUrls: ['./payroll-report.component.css']
})
export class PayrollReportComponent implements OnInit {
  pageLink: string = 'payroll-report';
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';

  reportData: PayrollReport[] = [];
  filter: PayrollFilter = new PayrollFilter();

  employees: Employee[] = [];
  shops: Shop[] = [];
  currentUser: User = new User();

  totalDays: number = 0;
  totalHours: number = 0;
  totalPayable: number = 0;

  @ViewChild('payrollGrid') payrollGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private ipayrollReportService: IPayrollReportService,
    private iemployeeService: IEmployeeService,
    private ishopService: IShopService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Code", field: "p_employee_code", width: 110 },
    { headerName: "Employee", field: "p_employee_name", flex: 1 },
    { headerName: "Shop", field: "p_shop_name", width: 120 },
    { headerName: "Pay Type", field: "p_pay_type", width: 100 },
    {
      headerName: "Rate", field: "p_rate", width: 120,
      valueFormatter: (p) => p.value != null ? Number(p.value).toFixed(2) : '-',
      cellStyle: { textAlign: 'right' }
    },
    {
      headerName: "Days Worked", field: "p_days_worked", width: 120,
      cellStyle: { textAlign: 'center', fontWeight: 'bold' }
    },
    {
      headerName: "Total Hours", field: "p_total_hours", width: 120,
      valueFormatter: (p) => Number(p.value).toFixed(2),
      cellStyle: { textAlign: 'right', fontWeight: 'bold' }
    },
    {
      headerName: "Payable", field: "p_payable", width: 130,
      valueFormatter: (p) => Number(p.value).toFixed(2),
      cellStyle: { textAlign: 'right', fontWeight: 'bold', color: '#28a745' }
    },
  ];

  defaultColDef = { sortable: true, filter: true };

  ngOnInit(): void {
    const now = new Date();
    this.filter.from_date = format(startOfMonth(now), 'yyyy-MM-dd');
    this.filter.to_date = format(endOfMonth(now), 'yyyy-MM-dd');
    this.loadReport();

    this.iemployeeService.getEmployees().subscribe(
      (data: Employee[]) => this.employees = data.filter(e => e.e_active_yn === 'Y'),
      (error: any) => this.log('getEmployees', error)
    );

    this.ishopService.getShops().subscribe(
      (data: Shop[]) => this.shops = data,
      (error: any) => this.log('getShops', error)
    );
  }

  loadReport(): void {
    this.ipayrollReportService.getPayrollReport(this.filter).subscribe(
      (data: PayrollReport[]) => {
        this.reportData = data;
        this.totalDays = data.reduce((sum, r) => sum + r.p_days_worked, 0);
        this.totalHours = data.reduce((sum, r) => sum + r.p_total_hours, 0);
        this.totalPayable = data.reduce((sum, r) => sum + r.p_payable, 0);
      },
      (error: any) => this.log('getPayrollReport', error)
    );
  }

  onRangeChange(range: DateRange): void {
    this.filter.from_date = range.from;
    this.filter.to_date = range.to;
    this.loadReport();
  }

  onFilterChange(): void { this.loadReport(); }

  onFilterEmployeeChange(value: any) {
    this.filter.employee = +value || 0;
    this.loadReport();
  }

  onFilterShopChange(value: any) {
    this.filter.shop = +value || 0;
    this.loadReport();
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.payrollGrid.api.sizeColumnsToFit(), 100);
  }

  onGridModelUpdated(event: ModelUpdatedEvent) {
    this.payrollGrid.api.autoSizeAllColumns();
  }

  onExport() {
    if (this.payrollGrid.api) {
      this.payrollGrid.api.exportDataAsCsv({ fileName: 'payroll-report.csv' });
    }
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
