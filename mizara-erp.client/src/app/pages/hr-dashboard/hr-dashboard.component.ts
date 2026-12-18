import { Component, ElementRef, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { ColDef, DomLayoutType } from 'ag-grid-community';
import { format, endOfMonth } from 'date-fns';
import Chart from 'chart.js/auto';
import { ReportParm } from '../../models/report.parms.model';
import { PayrollFilter, PayrollReport } from '../../models/payroll-report.model';
import { Shop } from '../../models/shop.model';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { IReportService } from '../../services/ireport.service';
import { IPayrollReportService } from '../../services/ipayroll-report.service';
import { IShopService } from '../../services/ishop.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ShopContextService } from '../../services/shop-context.service';
import { IAttendanceService } from '../../services/iattendance.service';
import { AttendanceBoard } from '../../models/attendance.model';

/** One row per month from dbo.getHrDashboard (oldest first). */
interface HrMonth {
  hd_month: string;
  hd_month_name: string;
  hd_employees: number;
  hd_fixed_employees: number;
  hd_hourly_employees: number;
  hd_worked_employees: number;
  hd_attendance_days: number;
  hd_total_hours: number;
  hd_fixed_salary: number;
  hd_hourly_salary: number;
  hd_total_salary: number;
}

@Component({
  selector: 'app-hr-dashboard',
  templateUrl: './hr-dashboard.component.html',
  styleUrls: ['./hr-dashboard.component.css']
})
export class HrDashboardComponent implements OnInit, OnDestroy {
  pageLink: string = 'hr-dashboard';
  currentUser: User = new User();
  shops: Shop[] = [];

  shop: number = 0;
  month: string = format(new Date(), 'yyyy-MM');
  months: number = 12;
  view: 'graph' | 'table' = 'graph';
  loading = false;

  trend: HrMonth[] = [];
  current: HrMonth | null = null;
  previous: HrMonth | null = null;
  employees: PayrollReport[] = [];

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('trendCanvas') trendCanvas?: ElementRef<HTMLCanvasElement>;
  private chart?: Chart;

  // Brand palette
  private readonly GREEN = '#07533D';
  private readonly GOLD = '#CFA86E';
  private readonly TEAL = '#669999';

  trendCols: ColDef[] = [
    { headerName: 'Month', field: 'hd_month_name', width: 120 },
    { headerName: 'Employees', field: 'hd_employees', width: 110, cellStyle: { textAlign: 'center' } },
    { headerName: 'Worked', field: 'hd_worked_employees', width: 100, headerTooltip: 'Employees with attendance', cellStyle: { textAlign: 'center' } },
    { headerName: 'Days', field: 'hd_attendance_days', width: 90, cellStyle: { textAlign: 'center' } },
    { headerName: 'Hours', field: 'hd_total_hours', width: 110, valueFormatter: p => this.num(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: 'Fixed Salary', field: 'hd_fixed_salary', width: 130, valueFormatter: p => this.num(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: 'Daily / Hourly Pay', field: 'hd_hourly_salary', width: 130, valueFormatter: p => this.num(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: 'Total Salary', field: 'hd_total_salary', flex: 1, minWidth: 130, valueFormatter: p => this.num(p.value), cellStyle: { textAlign: 'right', fontWeight: 'bold' } },
  ];

  employeeCols: ColDef[] = [
    { headerName: 'Code', field: 'p_employee_code', width: 100 },
    { headerName: 'Employee', field: 'p_employee_name', flex: 1, minWidth: 160 },
    { headerName: 'Shop', field: 'p_shop_name', width: 120 },
    { headerName: 'Pay Type', field: 'p_pay_type', width: 100 },
    { headerName: 'Days', field: 'p_days_worked', width: 80, cellStyle: { textAlign: 'center' } },
    { headerName: 'Hours', field: 'p_total_hours', width: 100, valueFormatter: p => this.num(p.value), cellStyle: { textAlign: 'right' } },
    { headerName: 'Salary', field: 'p_payable', width: 120, valueFormatter: p => this.num(p.value), cellStyle: { textAlign: 'right', fontWeight: 'bold' } },
  ];
  defaultColDef = { sortable: true, resizable: true };

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private ireportService: IReportService,
    private ipayrollReportService: IPayrollReportService,
    private ishopService: IShopService,
    public shopContext: ShopContextService,
    private iattendanceService: IAttendanceService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.shop = this.shopContext.shopId || 0;
    this.ishopService.getShops().subscribe(
      (data: Shop[]) => this.shops = data,
      (error: any) => this.log('getShops', error)
    );
    this.load();
  }

  ngOnDestroy(): void {
    this.chart?.destroy();
  }

  // ───────── today's attendance (attendance managers / supervisors / admin; hidden for others) ─────────
  today: AttendanceBoard | null = null;

  loadToday(): void {
    this.iattendanceService.getAttendanceBoard(null, this.shop).subscribe(
      (b: AttendanceBoard) => this.today = b,
      (error: any) => { this.today = null; if (error?.status !== 403 && error?.status !== 401) this.ierrorLog.createLog(this.pageLink, 'getAttendanceBoard', error.message, this.currentUser.u_id); }
    );
  }

  todayCount(status: string): number { return this.today?.staff.filter(s => s.status === status).length || 0; }
  get todayWorking() { return this.today?.staff.filter(s => s.status !== 'Not started') || []; }
  get todayCorrected(): number { return this.today?.staff.filter(s => s.a_corrected_yn === 'Y').length || 0; }
  checkIn(s: any): string {
    if (s.a_start_method === 'GPS') return s.a_start_distance_m != null ? `GPS ${s.a_start_distance_m} m` : 'GPS';
    if (s.a_start_method === 'Wi-Fi') return 'Shop Wi-Fi';
    if (s.a_start_method === 'Import') return 'Imported';
    return s.a_start_method ? 'Supervisor' : '';
  }

  load(): void {
    if (!this.month) { this.month = format(new Date(), 'yyyy-MM'); }
    this.loadToday();
    this.loading = true;

    const p = new ReportParm();
    p.rp_shop = +this.shop || 0;
    p.rp_month = this.month;
    p.rp_flag = String(this.months);
    this.ireportService.getHrDashboard(p).subscribe(
      (rows: any[]) => {
        this.trend = rows as HrMonth[];
        this.current = this.trend.length ? this.trend[this.trend.length - 1] : null;
        this.previous = this.trend.length > 1 ? this.trend[this.trend.length - 2] : null;
        this.loading = false;
        if (this.view === 'graph') { setTimeout(() => this.renderChart(), 100); }
      },
      (error: any) => { this.loading = false; this.log('getHrDashboard', error); }
    );

    // Employee breakdown for the selected month (same calculation as the Payroll Report)
    const start = new Date(this.month + '-01T00:00:00');
    const f = new PayrollFilter();
    f.shop = +this.shop || 0;
    f.from_date = format(start, 'yyyy-MM-dd');
    f.to_date = format(endOfMonth(start), 'yyyy-MM-dd');
    this.ipayrollReportService.getPayrollReport(f).subscribe(
      (data: PayrollReport[]) => this.employees = [...data].sort((a, b) => b.p_payable - a.p_payable),
      (error: any) => this.log('getPayrollReport', error)
    );
  }

  setView(v: 'graph' | 'table'): void {
    this.view = v;
    if (v === 'graph') { setTimeout(() => this.renderChart(), 100); }
  }

  /** % change vs previous month, or null when there is nothing to compare. */
  change(field: keyof HrMonth): number | null {
    if (!this.current || !this.previous) { return null; }
    const prev = Number(this.previous[field]) || 0;
    const cur = Number(this.current[field]) || 0;
    if (prev === 0) { return null; }
    return ((cur - prev) / prev) * 100;
  }

  get avgCostPerHour(): number {
    const h = Number(this.current?.hd_total_hours) || 0;
    return h > 0 ? (Number(this.current?.hd_total_salary) || 0) / h : 0;
  }

  get periodTotalSalary(): number {
    return this.trend.reduce((s, r) => s + (Number(r.hd_total_salary) || 0), 0);
  }

  get shopLabel(): string {
    if (!+this.shop) { return 'All shops'; }
    return this.shops.find(s => s.s_id == this.shop)?.s_name || '';
  }

  private renderChart(): void {
    this.chart?.destroy();
    const canvas = this.trendCanvas?.nativeElement;
    if (!canvas || !this.trend.length) { return; }

    this.chart = new Chart(canvas, {
      data: {
        labels: this.trend.map(r => r.hd_month_name),
        datasets: [
          { type: 'bar', label: 'Fixed salary', data: this.trend.map(r => +r.hd_fixed_salary), backgroundColor: this.GREEN, stack: 'salary', yAxisID: 'y', order: 2 },
          { type: 'bar', label: 'Daily / hourly pay', data: this.trend.map(r => +r.hd_hourly_salary), backgroundColor: this.GOLD, stack: 'salary', yAxisID: 'y', order: 2 },
          {
            type: 'line', label: 'Worked hours', data: this.trend.map(r => +r.hd_total_hours), borderColor: this.TEAL,
            backgroundColor: this.TEAL, tension: 0.3, pointRadius: 3, yAxisID: 'y1', order: 1
          },
        ]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        interaction: { mode: 'index', intersect: false },
        plugins: {
          legend: { position: 'bottom' },
          tooltip: {
            callbacks: {
              label: (ctx) => `${ctx.dataset.label}: ${this.num(ctx.parsed.y)}`,
              footer: (items) => {
                const i = items[0]?.dataIndex;
                return i == null ? '' : `Total salary: ${this.num(this.trend[i].hd_total_salary)}`;
              }
            }
          }
        },
        scales: {
          x: { stacked: true, grid: { display: false } },
          y: { stacked: true, beginAtZero: true, title: { display: true, text: 'Salary' } },
          y1: { position: 'right', beginAtZero: true, grid: { drawOnChartArea: false }, title: { display: true, text: 'Hours' } }
        }
      }
    });
  }

  downloadChart(): void {
    if (!this.chart) { return; }
    const a = document.createElement('a');
    a.href = this.chart.toBase64Image();
    a.download = `salary-trend-${this.month}.png`;
    a.click();
  }

  num(v: any): string {
    return (Number(v) || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
