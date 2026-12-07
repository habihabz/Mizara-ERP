import { Component, OnInit, OnDestroy, ViewChild } from '@angular/core';
import { ColDef, DomLayoutType, GridApi, GridReadyEvent, RowClassParams, RowStyle } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { ReportParm } from '../../models/report.parms.model';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { IReportService } from '../../services/ireport.service';
import { DataTableStructure } from '../../methods/datatable.structure';
import { applyDistinctFilter } from '../../directives/distinct.filter';
import { SnackBarService } from '../../services/isnackbar.service';
import { GridService } from '../../services/igrid.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { Router } from '@angular/router';
import Chart from 'chart.js/auto';
import { CountryCode } from '../../models/country.code.model';
import { ICountryCodeSerivice } from '../../services/icountry.code.service';

@Component({
  selector: 'app-monthly-sku-sales-variance-report',
  templateUrl: './monthly-sku-sales-variance-report.component.html',
  styleUrl: './monthly-sku-sales-variance-report.component.css'
})
export class MonthlySkuSalesVarianceReportComponent implements OnInit, OnDestroy {
  pageLink: string = 'monthly-sku-sales-variance-report';
  reportParms: ReportParm = new ReportParm();
  currentUser: User = new User();
  reportdata: any[] = [];
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  pinnedBottomRowData: any[] = [];
  gridApi!: GridApi;

  fromMonth: string = '';
  toMonth: string = '';
  includeSpecs: boolean = true;

  // View state: 'tabular' or 'graph'
  activeView: 'tabular' | 'graph' = 'tabular';

  // Graph state
  activeGraphType: 'bar-compare' | 'line-trend' | 'pie-sku' | 'doughnut-make' | 'doughnut-model' | 'doughnut-category' = 'bar-compare';
  graphLimit: number = 10;
  chartInstance: Chart | null = null;

  // Dynamic month columns
  monthCols: string[] = [];
  lastMonth: string = '';

  // KPI Summary
  latestMonthTotal: number = 0;
  highestMonthTotal: number = 0;
  highestMonthLabel: string = '';

  @ViewChild('varianceGrid') varianceGrid!: AgGridAngular;

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };

  defaultColDef = {
    sortable: true,
    filter: true,
    resizable: true
  };

  colDefs: ColDef[] = [];
  countrycodes: CountryCode[] = [];

  constructor(
    private iuserService: IuserService,
    private router: Router,
    private dataTableStructure: DataTableStructure,
    private snackBarService: SnackBarService,
    private igridService: GridService,
    private ierrorLog: IErrorLogService,
    private ireportService: IReportService,
    private icountryCodeService: ICountryCodeSerivice
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id === 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.includeSpecs = true;
    this.reportParms.rp_flag = 'false';
    this.reportParms.rp_country_code = 'All';
    this.fromMonth = '';
    this.toMonth = '';
    this.getNoonCountryCodes();
    // Do not load initially as requested: wait for user to select From Month & To Month and click Search
  }

  getNoonCountryCodes(): void {
    this.icountryCodeService.getNoonCountryCodes().subscribe({
      next: (data: CountryCode[]) => {
        this.countrycodes = (data || []).filter(c => c.cc_noon_code && c.cc_noon_code.trim() !== '');
        setTimeout(() => {
          if (typeof $ !== 'undefined') {
            $('#rp_country_code').val(this.reportParms.rp_country_code || 'All').trigger('change.select2');
          }
        }, 100);
      },
      error: (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getNoonCountryCodes', error.message, this.currentUser.u_id);
        }
      }
    });
  }

  ngOnDestroy(): void {
    if (this.chartInstance) {
      this.chartInstance.destroy();
      this.chartInstance = null;
    }
  }

  onGridReady(event: GridReadyEvent) {
    this.gridApi = event.api;
    setTimeout(() => {
      if (this.varianceGrid?.api) {
        this.igridService.resizeGridColumns(this.varianceGrid.api);
      }
    }, 500);
  }

  onCountryChange(country: any) {
    this.reportParms.rp_country_code = country || 'All';
    if (this.fromMonth && this.toMonth) {
      this.getMonthlySkuSalesVarianceReport();
    }
  }

  onMonthChange() {
    if (this.fromMonth && this.toMonth) {
      this.getMonthlySkuSalesVarianceReport();
    }
  }

  onSpecsToggle() {
    this.reportParms.rp_flag = this.includeSpecs ? 'false' : 'True';
    if (this.fromMonth && this.toMonth) {
      this.getMonthlySkuSalesVarianceReport();
    }
  }

  getMonthLabel(yearMonth: string): string {
    if (!yearMonth) return '';
    const parts = yearMonth.split('-');
    if (parts.length < 2) return yearMonth;
    const date = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, 1);
    return date.toLocaleString('en-US', { month: 'short', year: 'numeric' });
  }

  setView(view: 'tabular' | 'graph') {
    this.activeView = view;
    if (view === 'graph') {
      setTimeout(() => {
        this.renderCharts();
      }, 100);
    } else {
      setTimeout(() => {
        if (this.varianceGrid?.api) {
          this.igridService.resizeGridColumns(this.varianceGrid.api);
        }
      }, 100);
    }
  }

  setGraphType(type: 'bar-compare' | 'line-trend' | 'pie-sku' | 'doughnut-make' | 'doughnut-model' | 'doughnut-category') {
    this.activeGraphType = type;
    this.renderCharts();
  }

  setGraphLimit(limit: number) {
    this.graphLimit = limit;
    this.renderCharts();
  }

  downloadChart() {
    if (!this.chartInstance) return;
    const a = document.createElement('a');
    a.href = this.chartInstance.toBase64Image();
    a.download = `SKU_Sales_${this.activeGraphType}.png`;
    a.click();
  }

  updateTotals(data: any[]) {
    if (!data?.length || this.monthCols.length === 0) {
      this.latestMonthTotal = 0;
      this.highestMonthTotal = 0;
      this.highestMonthLabel = '';
      return;
    }

    const lastM = this.lastMonth;
    this.latestMonthTotal = data.reduce((sum, row) => sum + (Number(row[lastM]) || 0), 0);

    let maxTotal = 0;
    let maxLabel = '';
    this.monthCols.forEach(m => {
      const total = data.reduce((sum, row) => sum + (Number(row[m]) || 0), 0);
      if (total > maxTotal) {
        maxTotal = total;
        maxLabel = this.getMonthLabel(m);
      }
    });
    this.highestMonthTotal = maxTotal;
    this.highestMonthLabel = maxLabel;
  }

  getMonthlySkuSalesVarianceReport() {
    if (!this.fromMonth || !this.toMonth) {
      this.snackBarService.showError('Please select both From Month and To Month');
      return;
    }

    let [sYear, sMonth] = this.fromMonth.split('-');
    let [eYear, eMonth] = this.toMonth.split('-');

    if (this.fromMonth > this.toMonth) {
      [sYear, sMonth, eYear, eMonth] = [eYear, eMonth, sYear, sMonth];
    }

    const lastDay = new Date(parseInt(eYear, 10), parseInt(eMonth, 10), 0).getDate();
    this.reportParms.rp_date_range = `${sYear}-${sMonth}-01,${eYear}-${eMonth}-${String(lastDay).padStart(2, '0')}`;
    this.reportParms.rp_user = this.currentUser.u_id;
    this.reportParms.rp_flag = this.includeSpecs ? 'false' : 'True';

    this.ireportService.getMonthlySkuSalesVarianceReport(this.reportParms).subscribe(
      (data: any[]) => {
        if (!data || data.length === 0) {
          this.reportdata = [];
          this.colDefs = [];
          this.pinnedBottomRowData = [];
          this.monthCols = [];
          this.lastMonth = '';
          this.updateTotals([]);
          if (this.activeView === 'graph') {
            setTimeout(() => this.renderCharts(), 100);
          }
          return;
        }

        // Identify only dynamic month columns (format YYYY-MM) within selected range
        const allKeys = Object.keys(data[0] || {});
        this.monthCols = allKeys.filter(k => /^\d{4}-\d{2}$/.test(k)).sort();
        this.lastMonth = this.monthCols.length > 0 ? this.monthCols[this.monthCols.length - 1] : '';

        const rawDefs = this.dataTableStructure.getDatatableStructure(data);

        this.colDefs = applyDistinctFilter(rawDefs).map(col => {
          const f = col.field || '';

          if (f === 'SKU' || f === 'ns_sku') {
            return {
              ...col,
              headerName: 'SKU',
              pinned: 'left',
              minWidth: 160
            };
          }

          // Dynamic Month column (Daily Average) strictly in between From Month and To Month
          if (/^\d{4}-\d{2}$/.test(f)) {
            const label = this.getMonthLabel(f);
            return {
              ...col,
              headerName: `${label} (Avg)`,
              minWidth: 130,
              type: 'numericColumn',
              headerClass: 'ag-right-aligned-header',
              cellStyle: { textAlign: 'right' },
              valueFormatter: (params: any) => {
                if (params.value === null || params.value === undefined || params.value === '') return '-';
                const n = Number(params.value);
                return isNaN(n) ? params.value : n.toFixed(2);
              }
            };
          }

          return col;
        });

        this.reportdata = data;
        this.updateTotals(data);
        this.pinnedBottomRowData = [];

        if (this.activeView === 'graph') {
          setTimeout(() => {
            this.renderCharts();
          }, 100);
        } else {
          setTimeout(() => {
            if (this.varianceGrid?.api) {
              this.igridService.resizeGridColumns(this.varianceGrid.api);
            }
          }, 100);
        }
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getMonthlySkuSalesVarianceReport', error.message, this.currentUser.u_id);
          this.snackBarService.showError('Failed to load Monthly SKU Sales Variance Report');
        }
      }
    );
  }

  renderCharts() {
    if (this.activeView !== 'graph') return;

    const canvas = document.getElementById('varianceMainChart') as HTMLCanvasElement;
    if (!canvas) return;

    if (this.chartInstance) {
      this.chartInstance.destroy();
      this.chartInstance = null;
    }

    if (!this.reportdata || this.reportdata.length === 0 || this.monthCols.length === 0) return;

    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const colorPalette = [
      '#36a2eb', '#4bc0c0', '#ff6384', '#ff9f40', '#9966ff',
      '#ffcd56', '#20c997', '#0dcaf0', '#6f42c1', '#fd7e14',
      '#0d6efd', '#198754', '#d63384', '#6610f2', '#e83e8c'
    ];

    // Chart Type: Doughnut Make Share or Model Share
    if (this.activeGraphType === 'doughnut-make' || this.activeGraphType === 'doughnut-category' || this.activeGraphType === 'doughnut-model') {
      const isModel = this.activeGraphType === 'doughnut-model';
      const groupField = isModel ? 'Model' : 'Make';

      if (this.reportdata[0]?.[groupField] !== undefined) {
        const catMap: { [cat: string]: number } = {};
        this.reportdata.forEach(r => {
          const rawVal = r[groupField];
          const cat = (rawVal && String(rawVal).trim() !== '') ? String(rawVal).trim() : 'Unassigned';
          if (!catMap[cat]) catMap[cat] = 0;
          catMap[cat] += Number(r[this.lastMonth]) || 0;
        });

        let sortedEntries = Object.entries(catMap).sort((a, b) => b[1] - a[1]);
        if (this.graphLimit > 0 && sortedEntries.length > this.graphLimit) {
          const topEntries = sortedEntries.slice(0, this.graphLimit);
          const otherSum = sortedEntries.slice(this.graphLimit).reduce((sum, e) => sum + e[1], 0);
          if (otherSum > 0) {
            topEntries.push(['Others', Number(otherSum.toFixed(2))]);
          }
          sortedEntries = topEntries;
        }

        const categories = sortedEntries.map(e => e[0]);
        const catValues = sortedEntries.map(e => Number(e[1].toFixed(2)));
        const bgColors = categories.map((_, i) => colorPalette[i % colorPalette.length]);

        this.chartInstance = new Chart(ctx, {
          type: 'doughnut',
          data: {
            labels: categories,
            datasets: [{
              data: catValues,
              backgroundColor: bgColors,
              borderWidth: 2,
              hoverOffset: 6
            }]
          },
          options: {
            responsive: true,
            maintainAspectRatio: false,
            plugins: {
              legend: { position: 'bottom' },
              title: {
                display: true,
                text: `${groupField} Daily Average Share (${this.getMonthLabel(this.lastMonth)})`,
                font: { size: 16 }
              },
              tooltip: {
                callbacks: {
                  label: (item: any) => {
                    const val = item.raw || 0;
                    const total = catValues.reduce((a, b) => a + b, 0);
                    const pct = total > 0 ? ((val * 100) / total).toFixed(1) : '0';
                    return ` ${item.label}: ${val} (${pct}%)`;
                  }
                }
              }
            }
          }
        });
        return;
      } else {
        this.snackBarService.showError(`Please check "Include Specs" to view ${groupField} Share.`);
      }
    }

    // Sort SKUs by latest month descending
    let sortedData = [...this.reportdata].sort((a, b) => (Number(b[this.lastMonth]) || 0) - (Number(a[this.lastMonth]) || 0));

    const itemsToTake = this.graphLimit > 0 ? sortedData.slice(0, this.graphLimit) : sortedData;
    const barLabels = itemsToTake.map(r => {
      const { sku, lines } = this.getSkuLabelParts(r);
      return lines.length > 1 ? lines : sku;
    });
    const labels = itemsToTake.map(r => {
      const { sku, specText } = this.getSkuLabelParts(r);
      return specText ? `${sku} (${specText})` : sku;
    });

    // 1. Monthly Comparison (Grouped Bar Chart across months in selected range)
    if (this.activeGraphType === 'bar-compare') {
      const datasets = this.monthCols.map((m, idx) => ({
        label: `${this.getMonthLabel(m)}`,
        data: itemsToTake.map(r => Number(r[m]) || 0),
        backgroundColor: colorPalette[idx % colorPalette.length] + 'B3', // 70% opacity
        borderColor: colorPalette[idx % colorPalette.length],
        borderWidth: 1
      }));

      this.chartInstance = new Chart(ctx, {
        type: 'bar',
        data: { labels: barLabels, datasets },
        options: {
          responsive: true,
          maintainAspectRatio: false,
          plugins: {
            legend: { position: 'top' },
            title: {
              display: true,
              text: `SKU Monthly Average Comparison (${this.monthCols[0]} to ${this.lastMonth})`,
              font: { size: 16 }
            },
            tooltip: {
              callbacks: {
                title: (items: any[]) => {
                  const idx = items?.[0]?.dataIndex;
                  const row = idx !== undefined ? itemsToTake[idx] : null;
                  if (!row) return '';
                  const { sku, specText } = this.getSkuLabelParts(row);
                  return specText ? `${sku} - ${specText}` : sku;
                },
                label: (item: any) => ` ${item.dataset.label}: ${Number(item.raw).toFixed(2)} units/day`
              }
            }
          },
          scales: {
            y: {
              beginAtZero: true,
              title: { display: true, text: 'Daily Average Sales' }
            },
            x: {
              ticks: {
                maxRotation: 45,
                minRotation: 0,
                autoSkip: this.graphLimit === 0 || this.graphLimit > 20,
                font: { size: 11 }
              }
            }
          }
        }
      });
    }

    // 2. Monthly Trend (Line Chart across months in range)
    else if (this.activeGraphType === 'line-trend') {
      const monthLabels = this.monthCols.map(m => this.getMonthLabel(m));
      const topFew = itemsToTake.slice(0, Math.min(itemsToTake.length, 8)); // Top 8 lines max

      const datasets = topFew.map((row, idx) => {
        const { sku, specText } = this.getSkuLabelParts(row);
        return {
          label: specText ? `${sku} (${specText})` : sku,
          data: this.monthCols.map(m => Number(row[m]) || 0),
          borderColor: colorPalette[idx % colorPalette.length],
          backgroundColor: colorPalette[idx % colorPalette.length] + '33',
          fill: false,
          tension: 0.3
        };
      });

      this.chartInstance = new Chart(ctx, {
        type: 'line',
        data: { labels: monthLabels, datasets },
        options: {
          responsive: true,
          maintainAspectRatio: false,
          plugins: {
            legend: { position: 'top' },
            title: {
              display: true,
              text: `Monthly Sales Trend for Top SKUs`,
              font: { size: 16 }
            },
            tooltip: {
              callbacks: {
                label: (item: any) => ` ${item.dataset.label}: ${Number(item.raw).toFixed(2)} units/day`
              }
            }
          },
          scales: {
            y: {
              beginAtZero: true,
              title: { display: true, text: 'Daily Average Sales' }
            }
          }
        }
      });
    }

    // 3. SKU Share (Pie)
    else if (this.activeGraphType === 'pie-sku') {
      const curData = itemsToTake.map(r => Number(r[this.lastMonth]) || 0);

      const pieLabels = [...labels];
      const pieData = [...curData];
      if (this.graphLimit > 0 && sortedData.length > this.graphLimit) {
        const othersSum = sortedData.slice(this.graphLimit).reduce((sum, r) => sum + (Number(r[this.lastMonth]) || 0), 0);
        if (othersSum > 0) {
          pieLabels.push('Others');
          pieData.push(Number(othersSum.toFixed(2)));
        }
      }

      this.chartInstance = new Chart(ctx, {
        type: 'pie',
        data: {
          labels: pieLabels,
          datasets: [{
            data: pieData,
            backgroundColor: colorPalette.slice(0, pieLabels.length),
            borderWidth: 2,
            hoverOffset: 6
          }]
        },
        options: {
          responsive: true,
          maintainAspectRatio: false,
          plugins: {
            legend: { position: 'right' },
            title: {
              display: true,
              text: `SKU Daily Average Share (${this.getMonthLabel(this.lastMonth)})`,
              font: { size: 16 }
            },
            tooltip: {
              callbacks: {
                label: (item: any) => {
                  const val = item.raw || 0;
                  const total = pieData.reduce((a, b) => a + b, 0);
                  const pct = total > 0 ? ((val * 100) / total).toFixed(1) : '0';
                  return ` ${item.label}: ${val} (${pct}%)`;
                }
              }
            }
          }
        }
      });
    }
  }

  private getSkuLabelParts(row: any): { sku: string; specText: string; lines: string[] } {
    const sku = row?.['SKU'] ? String(row['SKU']).trim() : '';
    const model = row?.['Model'] ? String(row['Model']).trim() : '';
    const processor = row?.['Processor'] ? String(row['Processor']).trim() : '';
    const lines = [sku, model, processor].filter(Boolean);
    const specText = [model, processor].filter(Boolean).join(' | ');
    return { sku, specText, lines };
  }

  onFilterChanged() {
    this.pinnedBottomRowData = [];
  }

  updateTotalRow() {
    this.pinnedBottomRowData = [];
  }

  onExport() {
    if (this.varianceGrid?.api) {
      this.varianceGrid.api.exportDataAsCsv({
        fileName: 'MonthlySkuSalesReport.csv'
      });
    } else {
      this.snackBarService.showError('Grid Not Found');
    }
  }

  getRowStyleScheduled(params: RowClassParams<any, any>): RowStyle | undefined {
    if (params.data) {
      if (params.node?.rowPinned === 'bottom' || params.data['SKU'] === 'Total' || params.data['id'] === 'Total') {
        return {
          'background-color': '#669999',
          'color': '#fff',
          'font-weight': 'bold'
        };
      }
    }
    return undefined;
  }

  getTotalRowData(data: any[]): any {
    if (!data?.length) return {};

    const totalRow: any = { id: 'Total' };
    const keys = Object.keys(data[0]);

    keys.forEach((key) => {
      const lowerKey = key.toLowerCase();
      const isSkuCol = lowerKey.includes('sku');
      const isMonthCol = /^\d{4}-\d{2}$/.test(key);

      if (isSkuCol) {
        totalRow[key] = 'Total';
      } else if (isMonthCol) {
        const sum = data.reduce((acc, row) => acc + (Number(row[key]) || 0), 0);
        totalRow[key] = sum.toFixed(2);
      } else {
        totalRow[key] = '';
      }
    });

    return totalRow;
  }
}
