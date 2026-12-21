import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { Subscription } from 'rxjs';
import { CellValueChangedEvent, ColDef, DomLayoutType, GridReadyEvent, ModelUpdatedEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { format } from 'date-fns';
import Swal from 'sweetalert2';
import * as XLSX from 'xlsx';
import { Attendance, AttendanceBoard, AttendanceFilter, AttendanceImportLine, AttendanceImportResult } from '../../models/attendance.model';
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

  /** Tabs: daily entry (today board, managers only) and the records grid with inline editing. */
  tab: 'entry' | 'records' = localStorage.getItem('mizara.attendanceTab') === 'entry' ? 'entry' : 'records';
  /** Inline edits on the daily entry list, per staff member: start, end, note. */
  boardEdit: { [e_id: number]: { start: string; end: string; note: string; saving?: boolean } } = {};

  // today board (attendance managers / supervisors / admin; hidden for others)
  shops: Shop[] = [];
  boardDate: string = format(new Date(), 'yyyy-MM-dd');
  boardShop = 0;
  board: AttendanceBoard | null = null;
  boardLoading = false;
  allEmployees: Employee[] = [];

  // bulk import from Excel
  importFile = '';
  importLines: AttendanceImportLine[] = [];
  importResult: AttendanceImportResult[] = [];
  importOverwrite = false;
  importBusy = false;
  importSaved = false;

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
    {
      headerName: "Shop", field: "a_shop_name", editable: true, cellClass: 'att-editable',
      cellEditor: 'agSelectCellEditor', cellEditorParams: () => ({ values: this.shops.map(s => s.s_name) }),
      valueSetter: (p) => {
        const s = this.shops.find(x => x.s_name === p.newValue);
        if (!s || s.s_id === p.data.a_shop) return false;
        p.data.a_shop = s.s_id; p.data.a_shop_name = s.s_name; return true;
      }
    },
    {
      headerName: "Start", field: "a_start_time", editable: true, cellClass: 'att-editable',
      valueFormatter: (p) => this.formatTime(p.value), valueParser: (p) => this.parseTime(p.newValue, p.oldValue)
    },
    {
      headerName: "End", field: "a_end_time", editable: true, cellClass: 'att-editable',
      valueFormatter: (p) => this.formatTime(p.value), valueParser: (p) => this.parseTime(p.newValue, p.oldValue, true)
    },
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
    { headerName: "Remarks", field: "a_remarks", editable: true, cellClass: 'att-editable', cellEditor: 'agTextCellEditor', cellEditorParams: { maxLength: 500 } },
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
  setTab(t: 'entry' | 'records'): void {
    this.tab = t;
    localStorage.setItem('mizara.attendanceTab', t);
    if (t === 'records') setTimeout(() => this.attendanceGrid?.api?.sizeColumnsToFit(), 50);
  }

  loadBoard(): void {
    this.boardLoading = true;
    this.iattendanceService.getAttendanceBoard(this.boardDate || null, this.boardShop).subscribe(
      (b: AttendanceBoard) => {
        this.board = b;
        this.boardLoading = false;
        this.boardEdit = {};
        for (const s of b?.staff || []) {
          this.boardEdit[s.e_id] = { start: this.toInputTime(s.a_start_time) || '', end: this.toInputTime(s.a_end_time) || '', note: s.a_remarks || '' };
        }
        if (!b && this.tab === 'entry') this.tab = 'records';
      },
      (error: any) => { this.boardLoading = false; this.board = null; if (error?.status !== 403) this.log('getAttendanceBoard', error); }
    );
  }

  // ───────── inline editing: daily entry list ─────────
  get boardIsToday(): boolean { return this.boardDate === format(new Date(), 'yyyy-MM-dd'); }

  boardDirty(s: any): boolean {
    const e = this.boardEdit[s.e_id];
    if (!e) return false;
    return e.start !== (this.toInputTime(s.a_start_time) || '') || e.end !== (this.toInputTime(s.a_end_time) || '')
      || e.note !== (s.a_remarks || '');
  }

  /** Start / End now: fills the current time (today only) and saves. */
  boardNow(s: any, which: 'start' | 'end'): void {
    this.boardEdit[s.e_id][which] = format(new Date(), 'HH:mm');
    this.saveBoardRow(s);
  }

  boardReset(s: any): void {
    this.boardEdit[s.e_id] = { start: this.toInputTime(s.a_start_time) || '', end: this.toInputTime(s.a_end_time) || '', note: s.a_remarks || '' };
  }

  saveBoardRow(s: any): void {
    const e = this.boardEdit[s.e_id];
    if (!e.start) { this.snackBarService.showError(`Enter the start time for ${s.e_name}`); return; }
    if (e.end && e.end <= e.start) { this.snackBarService.showError('End time must be after start time'); return; }
    const save = (a: Attendance) => {
      a.a_start_time = e.start;
      a.a_end_time = e.end || null;
      a.a_remarks = e.note;
      a.a_cre_by = this.currentUser.u_id;
      e.saving = true;
      this.iattendanceService.createOrUpdateAttendance(a).subscribe(
        (r: DbResult) => {
          e.saving = false;
          if (r.message === 'Success') {
            this.snackBarService.showSuccess(`${s.e_name}: saved`);
            this.iattendanceService.refresh();
          } else this.snackBarService.showError(r.message);
        },
        (err: any) => { e.saving = false; this.snackBarService.showError('Could not save'); this.log('createOrUpdateAttendance', err); }
      );
    };
    if (s.a_id) {
      // keep the shop and other details of the saved record
      this.iattendanceService.getAttendance(s.a_id).subscribe(
        (a: Attendance) => { a.a_date = this.toInputDate(a.a_date); save(a); },
        (err: any) => this.log('getAttendance', err)
      );
    } else {
      const a = new Attendance();
      a.a_employee = s.e_id;
      a.a_date = this.boardDate;
      a.a_shop = this.boardShop || 0;   // 0 = home shop
      save(a);
    }
  }

  // ───────── inline editing: records grid ─────────
  onCellValueChanged(ev: CellValueChangedEvent): void {
    const d: Attendance = ev.data;
    if (ev.oldValue === ev.newValue) return;
    if (!d.a_start_time) { this.snackBarService.showError('Start time is required'); this.loadAttendances(); return; }
    const start = this.toInputTime(d.a_start_time) || '';
    const end = this.toInputTime(d.a_end_time);
    if (end && end <= start) { this.snackBarService.showError('End time must be after start time'); this.loadAttendances(); return; }
    const a = new Attendance();
    a.a_id = d.a_id;
    a.a_employee = d.a_employee;
    a.a_date = this.toInputDate(d.a_date);
    a.a_shop = d.a_shop || 0;
    a.a_start_time = start;
    a.a_end_time = end;
    a.a_remarks = d.a_remarks || '';
    a.a_cre_by = this.currentUser.u_id;
    this.iattendanceService.createOrUpdateAttendance(a).subscribe(
      (r: DbResult) => {
        if (r.message === 'Success') {
          this.snackBarService.showSuccess(`${d.a_employee_name}: ${ev.colDef.headerName} updated`);
          this.iattendanceService.refresh();   // reloads hours, amount and the correction note
        } else { this.snackBarService.showError(r.message); this.loadAttendances(); }
      },
      (err: any) => { this.snackBarService.showError('Could not save'); this.log('createOrUpdateAttendance', err); this.loadAttendances(); }
    );
  }

  /** Typed time (9:30, 930, 9.30 pm, 21:30) → HH:mm; empty end clears it; anything else keeps the old value. */
  private parseTime(v: any, old: any, allowEmpty = false): string | null {
    const s = String(v ?? '').trim().toLowerCase();
    if (!s) return allowEmpty ? null : old;
    const m = s.replace(/\s+/g, '').match(/^(\d{1,2})(?:[:.]?(\d{2}))?(am|pm|a|p)?$/);
    if (!m) { this.snackBarService.showError('Type the time like 09:30 or 9:30 pm'); return old; }
    let h = +m[1];
    const min = m[2] ? +m[2] : 0;
    if (m[3]?.startsWith('p') && h < 12) h += 12;
    if (m[3]?.startsWith('a') && h === 12) h = 0;
    if (h > 23 || min > 59) { this.snackBarService.showError('Type the time like 09:30 or 9:30 pm'); return old; }
    return `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}`;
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
    if (d.a_start_method === 'Import') return 'Imported from Excel';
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


  // ---------- Bulk import from Excel ----------
  openImport(): void {
    this.importFile = '';
    this.importLines = [];
    this.importResult = [];
    this.importOverwrite = false;
    this.importSaved = false;
    $('#attendanceImportModal').modal('show');
  }

  importCount(status: string): number { return this.importResult.filter(r => r.ai_status === status).length; }
  get importHasErrors(): boolean { return this.importCount('Error') > 0; }
  get importToSave(): number { return this.importCount('New') + this.importCount('Update'); }

  /** Template: an Attendance sheet to fill in, a Staff sheet with the codes and shops, and a How-to sheet. */
  downloadImportTemplate(): void {
    const wb = XLSX.utils.book_new();
    const att = XLSX.utils.aoa_to_sheet([['Employee Code', 'Date', 'Start', 'End', 'Shop', 'Remarks']]);
    att['!cols'] = [{ wch: 16 }, { wch: 12 }, { wch: 8 }, { wch: 8 }, { wch: 20 }, { wch: 30 }];
    XLSX.utils.book_append_sheet(wb, att, 'Attendance');
    const staff = XLSX.utils.aoa_to_sheet([
      ['Employee Code', 'Name', 'Home shop', 'Also works at', 'Active'],
      ...this.allEmployees.map(e => [e.e_code, e.e_name, e.e_shop_name || '', e.e_other_shop_names || '', e.e_active_yn])
    ]);
    staff['!cols'] = [{ wch: 16 }, { wch: 28 }, { wch: 20 }, { wch: 30 }, { wch: 8 }];
    XLSX.utils.book_append_sheet(wb, staff, 'Staff');
    const help = XLSX.utils.aoa_to_sheet([
      ['How to fill the Attendance sheet'],
      ['Employee Code', 'The code from the Staff sheet (the exact staff name also works).'],
      ['Date', 'The working day, e.g. 2026-12-01 or 01/12/2026 (day/month/year). Future days are not allowed.'],
      ['Start', 'Start time, e.g. 09:00 or 9:00 AM.'],
      ['End', 'End time, e.g. 21:30 or 9:30 PM. Leave empty if the staff member is still working.'],
      ['Shop', 'Optional. The shop worked at; empty = the staff member\'s home shop.'],
      ['Remarks', 'Optional note.'],
      [''],
      ['One row per staff member per day. Days of a released salary month cannot be imported.'],
      ['Days already entered are skipped unless you tick "Replace days already entered".'],
    ]);
    help['!cols'] = [{ wch: 18 }, { wch: 90 }];
    XLSX.utils.book_append_sheet(wb, help, 'How to');
    XLSX.writeFile(wb, 'attendance-import-template.xlsx');
  }

  onImportFile(event: any): void {
    const file: File | undefined = event.target?.files?.[0];
    event.target.value = '';
    if (!file) return;
    this.importFile = file.name;
    this.importLines = [];
    this.importResult = [];
    this.importSaved = false;
    const reader = new FileReader();
    reader.onload = (e: any) => {
      try {
        const wb = XLSX.read(new Uint8Array(e.target.result), { type: 'array' });
        const name = wb.SheetNames.find(n => n.trim().toLowerCase() === 'attendance') || wb.SheetNames[0];
        const rows: any[][] = XLSX.utils.sheet_to_json(wb.Sheets[name], { header: 1, raw: true, defval: '' });
        this.importLines = this.readImportRows(rows);
        if (!this.importLines.length) {
          Swal.fire('No rows', 'The Attendance sheet has no rows to import. Fill in one row per staff member per day.', 'warning');
          return;
        }
        if (this.importLines.length > 5000) {
          Swal.fire('Too many rows', 'Import at most 5000 rows at a time — split the file.', 'warning');
          this.importLines = [];
          return;
        }
        this.checkImport();
      } catch {
        Swal.fire('Cannot read the file', 'Choose an Excel (.xlsx / .xls) or CSV file.', 'error');
      }
    };
    reader.readAsArrayBuffer(file);
  }

  /** Finds the header row (the one with a "code" column) and reads the rows under it. */
  private readImportRows(rows: any[][]): AttendanceImportLine[] {
    const norm = (v: any) => String(v ?? '').trim().toLowerCase();
    let head = rows.findIndex(r => r.some(c => norm(c).includes('code')));
    const h = head >= 0 ? rows[head].map(norm) : [];
    const col = (test: (s: string) => boolean, fallback: number) => {
      const i = h.findIndex(test);
      return i >= 0 ? i : fallback;
    };
    const c = {
      code: col(s => s.includes('code'), 0),
      date: col(s => s.startsWith('date'), 1),
      start: col(s => s.startsWith('start') || s === 'in', 2),
      end: col(s => s.startsWith('end') || s === 'out', 3),
      shop: col(s => s.startsWith('shop'), 4),
      remarks: col(s => s.startsWith('remark') || s.startsWith('note'), 5),
    };
    const lines: AttendanceImportLine[] = [];
    rows.forEach((r, i) => {
      if (i <= head) return;
      if (!r.some(v => String(v ?? '').trim() !== '')) return;
      lines.push({
        row: i + 1,
        code: String(r[c.code] ?? '').trim(),
        date: this.excelDate(r[c.date]),
        start: this.excelTime(r[c.start]),
        end: this.excelTime(r[c.end]),
        shop: String(r[c.shop] ?? '').trim(),
        remarks: String(r[c.remarks] ?? '').trim(),
      });
    });
    return lines;
  }

  /** Excel serial number, yyyy-mm-dd or dd/mm/yyyy → yyyy-mm-dd (anything else is passed on and reported). */
  private excelDate(v: any): string {
    if (v === null || v === undefined || v === '') return '';
    if (typeof v === 'number') {
      const d = XLSX.SSF.parse_date_code(v);
      return d ? `${d.y}-${String(d.m).padStart(2, '0')}-${String(d.d).padStart(2, '0')}` : String(v);
    }
    if (v instanceof Date) return format(v, 'yyyy-MM-dd');
    const s = String(v).trim();
    let m = s.match(/^(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})/);
    if (m) return `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`;
    m = s.match(/^(\d{1,2})[-\/.](\d{1,2})[-\/.](\d{2,4})$/);
    if (m) {
      const y = m[3].length === 2 ? '20' + m[3] : m[3];
      return `${y}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`;
    }
    return s;
  }

  /** Excel time fraction, "09:30", "9.30" or "9:30 PM" → HH:mm (anything else is passed on and reported). */
  private excelTime(v: any): string {
    if (v === null || v === undefined || v === '') return '';
    if (typeof v === 'number') {
      const mins = Math.round((v - Math.floor(v)) * 1440) % 1440;
      return `${String(Math.floor(mins / 60)).padStart(2, '0')}:${String(mins % 60).padStart(2, '0')}`;
    }
    if (v instanceof Date) return format(v, 'HH:mm');
    const s = String(v).trim().toLowerCase();
    const m = s.match(/^(\d{1,2})(?:[:.](\d{2}))?(?::\d{2})?\s*(am|pm|a\.m\.|p\.m\.)?$/);
    if (!m) return String(v).trim();
    let hh = +m[1];
    const mm = m[2] ? +m[2] : 0;
    if (m[3]?.startsWith('p') && hh < 12) hh += 12;
    if (m[3]?.startsWith('a') && hh === 12) hh = 0;
    return `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}`;
  }

  checkImport(): void {
    if (!this.importLines.length) return;
    this.importBusy = true;
    this.importSaved = false;
    this.iattendanceService.importAttendance(this.importLines, false, this.importOverwrite).subscribe(
      (res: AttendanceImportResult[]) => { this.importResult = res; this.importBusy = false; },
      (error: any) => { this.importBusy = false; this.importError(error); this.log('importAttendance', error); }
    );
  }

  saveImport(): void {
    if (this.importHasErrors || !this.importToSave) return;
    const n = this.importToSave;
    Swal.fire({
      title: `Save ${n} attendance day${n === 1 ? '' : 's'}?`,
      text: this.importCount('Update') ? `${this.importCount('Update')} day(s) already entered will be replaced.` : '',
      icon: 'question',
      showCancelButton: true,
      confirmButtonText: 'Save',
    }).then(r => {
      if (!r.isConfirmed) return;
      this.importBusy = true;
      this.iattendanceService.importAttendance(this.importLines, true, this.importOverwrite).subscribe(
        (res: AttendanceImportResult[]) => {
          this.importBusy = false;
          this.importResult = res;
          if (res.some(x => x.ai_status === 'Error')) {
            Swal.fire('Not saved', 'Some rows have errors — fix them in the file and upload it again.', 'error');
            return;
          }
          this.importSaved = true;
          this.snackBarService.showSuccess(`${n} attendance day${n === 1 ? '' : 's'} imported`);
          this.loadAttendances();
          this.loadBoard();
        },
        (error: any) => { this.importBusy = false; this.importError(error); this.log('importAttendance', error); }
      );
    });
  }

  private importError(error: any): void {
    if (error?.status === 403) Swal.fire('Not allowed', 'Only attendance managers, supervisors and admins can import attendance.', 'error');
    else Swal.fire('Import failed', error?.error?.message || error?.message || 'Please try again.', 'error');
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
