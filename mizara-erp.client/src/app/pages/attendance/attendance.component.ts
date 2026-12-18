import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { Subscription } from 'rxjs';
import { ColDef, DomLayoutType, GridReadyEvent, ModelUpdatedEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format } from 'date-fns';
import Swal from 'sweetalert2';
import { Attendance, AttendanceBoard, AttendanceFilter } from '../../models/attendance.model';
import { Shop } from '../../models/shop.model';
import { IShopService } from '../../services/ishop.service';
import { Employee } from '../../models/employee.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { IuserService } from '../../services/iuser.service';
import { IAttendanceService } from '../../services/iattendance.service';
import { IEmployeeService } from '../../services/iemployee.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { ActionRendererComponent } from '../../directives/action.renderer';
declare var $: any;

@Component({
  selector: 'app-attendance',
  templateUrl: './attendance.component.html',
  styleUrls: ['./attendance.component.css']
})
export class AttendanceComponent implements OnInit, OnDestroy {
  pageLink: string = 'attendance';
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';

  attendances: Attendance[] = [];
  attendance: Attendance = new Attendance();
  filter: AttendanceFilter = new AttendanceFilter();

  employees: Employee[] = [];
  currentUser: User = new User();
  subscription: Subscription = new Subscription();

  totalHours: number = 0;
  totalAmount: number = 0;
  recordCount: number = 0;

  // today board (attendance managers / supervisors / admin; hidden for others)
  shops: Shop[] = [];
  boardDate: string = format(new Date(), 'yyyy-MM-dd');
  boardShop = 0;
  board: AttendanceBoard | null = null;
  boardLoading = false;
  allEmployees: Employee[] = [];

  @ViewChild('attendanceGrid') attendanceGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private iattendanceService: IAttendanceService,
    private iemployeeService: IEmployeeService,
    private ishopService: IShopService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  colDefs: ColDef[] = [
    { headerName: "Date", field: "a_date", valueFormatter: (p) => this.formatDate(p.value), sort: 'desc' },
    { headerName: "Code", field: "a_employee_code" },
    { headerName: "Employee", field: "a_employee_name" },
    { headerName: "Shop", field: "a_shop_name" },
    { headerName: "Start", field: "a_start_time", valueFormatter: (p) => this.formatTime(p.value) },
    { headerName: "End", field: "a_end_time", valueFormatter: (p) => this.formatTime(p.value) },
    {
      headerName: "Hours", field: "a_hours",
      valueFormatter: (p) => p.value != null ? Number(p.value).toFixed(2) : '-',
      cellStyle: { fontWeight: 'bold' }
    },
    {
      headerName: "Check-in", field: "a_start_method", valueGetter: (p) => this.methodText(p.data),
      cellStyle: (p) => ({ color: p.data?.a_self_yn === 'Y' ? '#1e7e34' : '#555' })
    },
    {
      headerName: "Corrected", field: "a_corrected_yn",
      valueGetter: (p) => p.data?.a_corrected_yn === 'Y'
        ? `was ${this.formatTime(p.data.a_orig_start)}–${p.data.a_orig_end ? this.formatTime(p.data.a_orig_end) : 'no end'} · ${p.data.a_upd_by_name || ''}` : '',
      cellStyle: { color: '#b8860b' }
    },
    { headerName: "Pay Type", field: "a_pay_type" },
    {
      headerName: "Amount", valueGetter: (p) => {
        const d = p.data;
        if (d.a_salary != null && d.a_pay_type === 'Daily') return Number(d.a_salary).toFixed(2);
        if (d.a_hours != null && d.a_salary != null && d.a_pay_type === 'Hourly')
          return (d.a_hours * d.a_salary).toFixed(2);
        return '';
      }
    },
    { headerName: "Remarks", field: "a_remarks" },
    { headerName: "Recorded By", field: "a_cre_by_name" },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit',
        onEdit: (data: any) => this.onAction('edit', data)
      }
    },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams: {
        name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger', icon: 'fa fa-trash',
        onDelete: (data: any) => this.onAction('delete', data)
      }
    },
  ];

  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true };

  ngOnInit(): void {
    // Default filter: current month
    const now = new Date();
    this.filter.from_date = format(new Date(now.getFullYear(), now.getMonth(), 1), 'yyyy-MM-dd');
    this.filter.to_date = format(now, 'yyyy-MM-dd');

    this.loadAttendances();
    this.subscription.add(
      this.iattendanceService.refresh$.subscribe(() => { this.loadAttendances(); this.loadBoard(); })
    );

    this.iemployeeService.getEmployees().subscribe(
      (data: Employee[]) => { this.allEmployees = data; this.employees = data.filter(e => e.e_active_yn === 'Y'); },
      (error: any) => this.log('getEmployees', error)
    );
    this.ishopService.getShops().subscribe((d: Shop[]) => this.shops = d, (e: any) => this.log('getShops', e));
    this.loadBoard();
  }

  // ───────── today board ─────────
  loadBoard(): void {
    this.boardLoading = true;
    this.iattendanceService.getAttendanceBoard(this.boardDate || null, this.boardShop).subscribe(
      (b: AttendanceBoard) => { this.board = b; this.boardLoading = false; },
      (error: any) => { this.boardLoading = false; this.board = null; if (error?.status !== 403) this.log('getAttendanceBoard', error); }
    );
  }

  boardCount(status: string): number { return this.board?.staff.filter(s => s.status === status).length || 0; }
  get boardCorrectedToday(): number { return this.board?.staff.filter(s => s.a_corrected_yn === 'Y').length || 0; }

  /** Fix: open the record (or a new one for a staff member who has not started). */
  fixBoard(s: { a_id: number | null; e_id: number; e_shop?: number }): void {
    if (s.a_id) { this.onEdit({ a_id: s.a_id }); return; }
    this.createAttendance();
    this.attendance.a_employee = s.e_id;
    this.attendance.a_date = this.boardDate;
    this.attendance.a_shop = s.e_shop || 0;
    this.setSelect2Values();
  }

  methodText(d: any): string {
    if (!d?.a_start_method) return '';
    if (d.a_start_method === 'GPS') return d.a_start_distance_m != null ? `GPS ${d.a_start_distance_m} m` : 'GPS';
    if (d.a_start_method === 'Wi-Fi') return 'Shop Wi-Fi';
    return 'Entered by supervisor';
  }

  /** Shops the selected staff member may work at (home + other shops). */
  get formShops(): Shop[] {
    const e = this.allEmployees.find(x => x.e_id === this.attendance.a_employee);
    if (!e) return this.shops;
    const ids = [e.e_shop, ...(e.e_other_shops || '').split(',').map(x => +x)].filter(x => x > 0);
    const list = this.shops.filter(s => ids.includes(s.s_id) || s.s_id === this.attendance.a_shop);
    return list.length ? list : this.shops;
  }

  ngOnDestroy(): void { this.subscription.unsubscribe(); }

  loadAttendances(): void {
    this.iattendanceService.getAttendances(this.filter).subscribe(
      (data: Attendance[]) => {
        this.attendances = data;
        this.recordCount = data.length;
        this.totalHours = data.reduce((sum, a) => sum + (a.a_hours || 0), 0);
        this.totalAmount = data.reduce((sum, a) => {
          if (a.a_salary && a.a_pay_type === 'Daily') return sum + Number(a.a_salary);
          if (a.a_hours && a.a_salary && a.a_pay_type === 'Hourly')
            return sum + a.a_hours * a.a_salary;
          return sum;
        }, 0);
      },
      (error: any) => this.log('getAttendances', error)
    );
  }

  onFilterChange(): void { this.loadAttendances(); }

  onAction(action: string, data: any) {
    if (action === 'edit') this.onEdit(data);
    else if (action === 'delete') this.onDelete(data);
  }

  createAttendance(): void {
    this.attendance = new Attendance();
    this.attendance.a_date = format(new Date(), 'yyyy-MM-dd');
    this.setSelect2Values();
    $('#attendanceFormModal').modal('show');
  }

  onEdit(data: any): void {
    this.iattendanceService.getAttendance(data.a_id).subscribe(
      (a: Attendance) => {
        a.a_date = this.toInputDate(a.a_date);
        a.a_start_time = this.toInputTime(a.a_start_time) || '';
        a.a_end_time = this.toInputTime(a.a_end_time);
        this.attendance = a;
        this.setSelect2Values();
        $('#attendanceFormModal').modal('show');
      },
      (error: any) => this.log('getAttendance', error)
    );
  }

  onDelete(data: any): void {
    Swal.fire({
      title: 'Delete attendance record?',
      text: `${data.a_employee_name} — ${this.formatDate(data.a_date)}`,
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: 'Delete',
      confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.iattendanceService.deleteAttendance(data.a_id).subscribe(
        (result: DbResult) => {
          if (result.message === "Success") {
            this.snackBarService.showSuccess("Successfully Removed");
            this.iattendanceService.refresh();
          } else {
            this.snackBarService.showError(result.message);
          }
        },
        (error: any) => this.log('deleteAttendance', error)
      );
    });
  }

  createOrUpdateAttendance(): void {
    const a = this.attendance;
    if (!a.a_employee) {
      this.snackBarService.showError("Please select an employee");
      return;
    }
    if (!a.a_date) {
      this.snackBarService.showError("Please enter the date");
      return;
    }
    if (!a.a_start_time) {
      this.snackBarService.showError("Please enter the start time");
      return;
    }
    if (a.a_end_time && a.a_end_time <= a.a_start_time) {
      this.snackBarService.showError("End time must be after start time");
      return;
    }

    a.a_cre_by = this.currentUser.u_id;
    this.iattendanceService.createOrUpdateAttendance(a).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {
          this.snackBarService.showSuccess(a.a_id ? "Successfully Updated" : "Successfully Created");
          this.iattendanceService.refresh();
          this.attendance = new Attendance();
          this.setSelect2Values();
          $('#attendanceFormModal').modal('hide');
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => this.log('createOrUpdateAttendance', error)
    );
  }

  get calculatedHours(): string {
    const a = this.attendance;
    if (a.a_start_time && a.a_end_time && a.a_end_time > a.a_start_time) {
      const [sh, sm] = a.a_start_time.split(':').map(Number);
      const [eh, em] = a.a_end_time.split(':').map(Number);
      const mins = (eh * 60 + em) - (sh * 60 + sm);
      const h = Math.floor(mins / 60);
      const m = mins % 60;
      return `${h}h ${m}m (${(mins / 60).toFixed(2)} hrs)`;
    }
    return '-';
  }

  onEmployeeChange(value: any) { this.attendance.a_employee = +value || 0; }
  onFilterEmployeeChange(value: any) {
    this.filter.employee = +value || 0;
    this.loadAttendances();
  }

  setSelect2Values() {
    $("#a_employee").val(this.attendance.a_employee || 0).trigger('change');
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.attendanceGrid.api.sizeColumnsToFit(), 100);
  }
  onGridModelUpdated(event: ModelUpdatedEvent) {
    this.attendanceGrid.api.autoSizeAllColumns();
  }

  onExport() {
    if (this.attendanceGrid.api) {
      this.attendanceGrid.api.exportDataAsCsv({ fileName: 'attendance.csv' });
    }
  }

  private formatDate(value: any): string {
    return value ? format(new Date(value), 'yyyy-MM-dd') : '';
  }

  private formatTime(value: any): string {
    if (!value) return '-';
    const s = String(value);
    return s.length >= 5 ? s.substring(0, 5) : s;
  }

  private toInputDate(value: any): string | null {
    return value ? String(value).substring(0, 10) : null;
  }

  private toInputTime(value: any): string | null {
    if (!value) return null;
    const s = String(value);
    return s.length >= 5 ? s.substring(0, 5) : s;
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
