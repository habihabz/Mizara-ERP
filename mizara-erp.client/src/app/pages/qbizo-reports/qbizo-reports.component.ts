import { Component, ElementRef, HostListener, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, RowClickedEvent } from 'ag-grid-community';
import Chart from 'chart.js/auto';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
import { SnackBarService } from '../../services/isnackbar.service';
declare var $: any;

type Tab = 'dashboard' | 'daily' | 'monthly' | 'items' | 'margins' | 'ageing' | 'forecast' | 'mix' | 'offers' | 'suppliers';

const GREEN = '#07533D', GREEN_DEEP = '#043325', GOLD = '#CFA86E', GOLD_DARK = '#A9844A', TEAL = '#669999';
const PALETTE = ['#07533D', '#CFA86E', '#669999', '#A9844A', '#2e8b6e', '#E8CF9F', '#4f6d7a', '#c97b63', '#8fb9a8', '#d4a5a5', '#7a6c5d', '#b5c99a'];

/**
 * Offline ERP > Qbizo Reports: shop billing (Qbizo POS) — KPIs, daily sales, monthly trend, best sellers, categories,
 * payment methods, busy hours. Data comes from the desktop app (read-only queries on the shop network).
 */
@Component({
  selector: 'app-qbizo-reports',
  templateUrl: './qbizo-reports.component.html',
  styleUrls: ['./qbizo-reports.component.css']
})
export class QbizoReportsComponent implements OnInit, OnDestroy {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  tab: Tab = 'dashboard';
  loading = false;
  error = '';
  errorCode = '';

  presets = [
    { key: 'today', label: 'Today' }, { key: 'yesterday', label: 'Yesterday' }, { key: 'week', label: 'This week' },
    { key: 'month', label: 'This month' }, { key: 'lastmonth', label: 'Last month' }, { key: '30', label: 'Last 30 days' },
    { key: 'year', label: 'This year' }, { key: 'custom', label: 'Custom' },
  ];
  preset = 'month';
  from = '';
  to = '';

  // data
  kpi: any = null;
  prev: any = null;
  daily: any[] = [];
  months: any[] = [];
  monthsBack = 12;
  hours: any[] = [];
  weekdays: any[] = [];
  /** Weekly comparison (dashboard): always counted back from today, whatever dates are picked. Weeks start Monday. */
  weeks: { label: string; from: string; to: string; bills: number; sales: number; net_sales: number; profit: number; gp: number | null; change: number | null; current: boolean }[] = [];
  weekCmp: { cur: number; prev: number; change: number | null; days: number; curDays: (number | null)[]; prevDays: number[] } | null = null;
  items: any[] = [];
  itemLimit = 50;
  groups: any[] = [];
  categories: any[] = [];
  payments: any[] = [];
  lastBill = '';

  // drill-down
  billDay = '';
  bills: any[] = [];
  bill: any = null;
  billItems: any[] = [];

  private charts: { [k: string]: Chart } = {};

  // grids
  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('dailyGrid') dailyGrid?: AgGridAngular;
  @ViewChild('monthGrid') monthGrid?: AgGridAngular;
  @ViewChild('itemGrid') itemGrid?: AgGridAngular;
  @ViewChild('groupGrid') groupGrid?: AgGridAngular;
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  totalRowStyle = (p: any) => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : undefined;

  dailyCols: ColDef[] = [
    { headerName: 'Date', field: 'day', width: 120, pinned: 'left', valueFormatter: p => p.node?.rowPinned ? 'Total' : this.dayLabel(p.value), cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Day', field: 'weekday', width: 105 },
    { headerName: 'Bills', field: 'bills', width: 85, type: 'rightAligned' },
    { headerName: 'Qty', field: 'qty', width: 85, type: 'rightAligned', valueFormatter: p => this.num(p.value) },
    { headerName: 'Sales', field: 'sales', width: 120, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Returns', field: 'returns', width: 105, type: 'rightAligned', valueFormatter: p => p.value ? this.money(p.value) : '' },
    { headerName: 'Net sales', field: 'net_sales', width: 125, type: 'rightAligned', valueFormatter: p => this.money(p.value), cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Profit', field: 'profit', width: 115, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Margin', colId: 'margin', width: 90, type: 'rightAligned', valueGetter: p => this.pctOf(p.data?.profit, p.data?.sales) },
    { headerName: 'Avg bill', colId: 'avg', width: 100, type: 'rightAligned', valueGetter: p => p.data?.bills ? this.money(p.data.sales / p.data.bills) : '' },
    { headerName: 'Cash', field: 'cash', width: 110, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Bank / UPI', field: 'bank', width: 115, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Discount', field: 'discount', width: 100, type: 'rightAligned', valueFormatter: p => p.value ? this.money(p.value) : '' },
  ];
  monthCols: ColDef[] = [
    { headerName: 'Month', field: 'month', width: 130, pinned: 'left', valueFormatter: p => p.node?.rowPinned ? 'Total' : this.monthLabel(p.value), cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Days', field: 'days', width: 80, type: 'rightAligned' },
    { headerName: 'Bills', field: 'bills', width: 85, type: 'rightAligned' },
    { headerName: 'Qty', field: 'qty', width: 90, type: 'rightAligned', valueFormatter: p => this.num(p.value) },
    { headerName: 'Sales', field: 'sales', width: 125, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Returns', field: 'returns', width: 105, type: 'rightAligned', valueFormatter: p => p.value ? this.money(p.value) : '' },
    { headerName: 'Net sales', field: 'net_sales', width: 130, type: 'rightAligned', valueFormatter: p => this.money(p.value), cellStyle: { fontWeight: 'bold' } },
    {
      headerName: 'vs last month', field: 'growth', width: 120, type: 'rightAligned',
      valueFormatter: p => p.value == null ? '' : (p.value > 0 ? '▲ ' : p.value < 0 ? '▼ ' : '') + Math.abs(p.value).toFixed(1) + '%',
      cellStyle: p => p.node?.rowPinned ? null : ({ color: p.value > 0 ? GREEN : p.value < 0 ? '#d9534f' : '#555', fontWeight: 'bold' }) as any
    },
    { headerName: 'Profit', field: 'profit', width: 120, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Margin', colId: 'margin', width: 90, type: 'rightAligned', valueGetter: p => this.pctOf(p.data?.profit, p.data?.sales) },
    { headerName: 'Per day', colId: 'perday', width: 110, type: 'rightAligned', valueGetter: p => p.data?.days ? this.money(p.data.net_sales / p.data.days) : '' },
    { headerName: 'Avg bill', colId: 'avg', width: 100, type: 'rightAligned', valueGetter: p => p.data?.bills ? this.money(p.data.sales / p.data.bills) : '' },
  ];
  itemCols: ColDef[] = [
    { headerName: '#', colId: 'rank', width: 65, valueGetter: p => p.node?.rowPinned ? '' : (p.node?.rowIndex ?? 0) + 1 },
    { headerName: 'Item', field: 'item', flex: 1, minWidth: 220, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => p.node?.rowPinned ? 'Total' : p.value },
    { headerName: 'Code', field: 'code', width: 100 },
    { headerName: 'Group', field: 'item_group', width: 150 },
    { headerName: 'Category', field: 'category', width: 130 },
    { headerName: 'Qty', field: 'qty', width: 85, type: 'rightAligned', valueFormatter: p => this.num(p.value) },
    { headerName: 'Bills', field: 'bills', width: 80, type: 'rightAligned' },
    { headerName: 'Sales', field: 'sales', width: 115, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Profit', field: 'profit', width: 110, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Margin', colId: 'margin', width: 90, type: 'rightAligned', valueGetter: p => this.pctOf(p.data?.profit, p.data?.sales) },
  ];
  groupCols: ColDef[] = [
    { headerName: 'Category', field: 'category', width: 150, rowGroup: false, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => p.node?.rowPinned ? 'Total' : p.value },
    { headerName: 'Group', field: 'item_group', flex: 1, minWidth: 180 },
    { headerName: 'Qty', field: 'qty', width: 90, type: 'rightAligned', valueFormatter: p => this.num(p.value) },
    { headerName: 'Bills', field: 'bills', width: 80, type: 'rightAligned' },
    { headerName: 'Sales', field: 'sales', width: 120, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Share', colId: 'share', width: 85, type: 'rightAligned', valueGetter: p => p.node?.rowPinned ? '100%' : this.pctOf(p.data?.sales, this.groupSales) },
    { headerName: 'Profit', field: 'profit', width: 110, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Margin', colId: 'margin', width: 90, type: 'rightAligned', valueGetter: p => this.pctOf(p.data?.profit, p.data?.sales) },
  ];

  // ───────── margins (price list GP %, stock in hand, real GP % in the period) ─────────
  margins: any[] = [];
  marginView: any[] = [];
  marginTotal: any[] = [];
  marginCats: string[] = [];
  marginCat = '';
  marginFilter = 'all';   // all | low | loss | nocost | instock | negstock | sold
  lowGp = 20;
  marginSearch = '';
  mk = { items: 0, low: 0, loss: 0, nocost: 0, stockCost: 0, stockValue: 0, stockGp: 0, soldSales: 0, soldProfit: 0 };
  @ViewChild('marginGrid') marginGrid?: AgGridAngular;
  /** GP % cell colour: red below cost / under 10 %, amber under the "low margin" line, green above. */
  private gpStyle = (v: any) => v == null || v === '' ? null
    : ({ fontWeight: 'bold', color: v <= 0 ? '#fff' : v < 10 ? '#d9534f' : v < this.lowGp ? '#c27c0e' : GREEN, background: v <= 0 ? '#d9534f' : null }) as any;
  marginCols: ColDef[] = [
    { headerName: 'Item', field: 'item', pinned: 'left', minWidth: 220, flex: 1, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => p.node?.rowPinned ? 'Total' : p.value },
    { headerName: 'Code', field: 'code', width: 95 },
    { headerName: 'Group', field: 'item_group', width: 140 },
    { headerName: 'Category', field: 'category', width: 120 },
    { headerName: 'Selling price', field: 'sell_price', width: 115, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
    { headerName: 'Purchase price', field: 'purchase_price', width: 125, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
    { headerName: 'Profit / unit', field: 'unit_profit', width: 110, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
    { headerName: 'GP %', field: 'gp_pct', width: 90, type: 'rightAligned', sort: 'asc', valueFormatter: p => this.pct(p.value), cellStyle: p => p.node?.rowPinned ? null : this.gpStyle(p.value),
      headerTooltip: 'Gross profit on the selling price: (selling − purchase) ÷ selling' },
    { headerName: 'Markup %', field: 'markup_pct', width: 100, type: 'rightAligned', valueFormatter: p => this.pct(p.value), headerTooltip: 'Profit on the purchase price: (selling − purchase) ÷ purchase' },
    { headerName: 'MRP', field: 'mrp', width: 85, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
    { headerName: 'Stock', field: 'stock', width: 85, type: 'rightAligned', valueFormatter: p => this.num(p.value), cellStyle: p => p.value < 0 ? { color: '#d9534f', fontWeight: 'bold' } : null as any },
    { headerName: 'Stock at cost', field: 'stock_cost', width: 120, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Stock at selling', field: 'stock_value', width: 130, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Sold qty', field: 'sold_qty', width: 90, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '', headerTooltip: 'Sold in the selected dates' },
    { headerName: 'Sales', field: 'sold_sales', width: 105, type: 'rightAligned', valueFormatter: p => p.value ? this.money(p.value) : '', headerTooltip: 'Sold in the selected dates (after discounts)' },
    { headerName: 'Actual profit', field: 'sold_profit', width: 115, type: 'rightAligned', valueFormatter: p => p.value ? this.money(p.value) : '' },
    { headerName: 'Actual GP %', field: 'sold_gp_pct', width: 110, type: 'rightAligned', valueFormatter: p => this.pct(p.value), cellStyle: p => p.node?.rowPinned ? null : this.gpStyle(p.value),
      headerTooltip: 'Real GP % of what sold in the selected dates, after bill discounts' },
  ];

  /** Applies the margin filters, then works out the KPI cards and the totals row for what is shown. */
  applyMarginFilter() {
    const q = this.marginSearch.trim().toLowerCase();
    const low = Number(this.lowGp) || 0;
    this.marginView = this.margins.filter(r => {
      if (this.marginCat && (r.category || 'Other') !== this.marginCat) return false;
      if (q && !(`${r.item} ${r.code} ${r.item_group}`.toLowerCase().includes(q))) return false;
      switch (this.marginFilter) {
        case 'low': return r.gp_pct != null && r.gp_pct < low;
        case 'loss': return r.purchase_price > 0 && r.sell_price <= r.purchase_price;
        case 'nocost': return !(r.purchase_price > 0) || !(r.sell_price > 0);
        case 'instock': return r.stock > 0;
        case 'negstock': return r.stock < 0;
        case 'sold': return r.sold_qty > 0;
      }
      return true;
    });
    const v = this.marginView, stockCost = this.sum(v, 'stock_cost'), stockValue = this.sum(v, 'stock_value');
    this.mk = {
      items: v.length,
      low: v.filter(r => r.gp_pct != null && r.gp_pct < low).length,
      loss: v.filter(r => r.purchase_price > 0 && r.sell_price <= r.purchase_price).length,
      nocost: v.filter(r => !(r.purchase_price > 0)).length,
      stockCost, stockValue, stockGp: stockValue ? (stockValue - stockCost) * 100 / stockValue : 0,
      soldSales: this.sum(v, 'sold_sales'), soldProfit: this.sum(v, 'sold_profit'),
    };
    const sold = this.mk.soldSales;
    this.marginTotal = [{ item: '', stock: this.sum(v, 'stock'), stock_cost: stockCost, stock_value: stockValue, sold_qty: this.sum(v, 'sold_qty'),
      sold_sales: sold, sold_profit: this.mk.soldProfit, sold_gp_pct: sold ? this.mk.soldProfit * 100 / sold : null, gp_pct: null }];
    setTimeout(() => this.drawCharts(), 50);
  }

  // ───────── stock ageing (FIFO, as on today) ─────────
  ageing: any[] = [];
  ageView: any[] = [];
  ageTotal: any[] = [];
  ageCats: string[] = [];
  ageCat = '';
  ageFilter = 'all';   // all | nosale15 | nosale30 | nosale60 | never | old60 | slow
  ageSearch = '';
  /** Ageing days filter, sent to Qbizo: only pieces this many days old count (stock, value, bands). '' = any age. */
  ageDays = '';
  ageMin: number | null = null;
  ageMax: number | null = null;
  readonly ageDayOptions = [
    { key: '', label: 'Any age' }, { key: '0-30', label: '0–30 days' }, { key: '31-60', label: '31–60 days' }, { key: '61-90', label: '61–90 days' },
    { key: '91-180', label: '91–180 days' }, { key: '181-365', label: '181–365 days' }, { key: '31-', label: 'Over 30 days' },
    { key: '61-', label: 'Over 60 days' }, { key: '91-', label: 'Over 90 days' }, { key: '181-', label: 'Over 180 days' },
    { key: '366-', label: 'Over 1 year' }, { key: 'custom', label: 'Custom…' },
  ];
  ak = { items: 0, stockCost: 0, v30: 0, v60: 0, v90: 0, v180: 0, v181: 0, avgAge: 0, deadCost: 0, deadItems: 0, neverCost: 0, neverItems: 0 };
  readonly ageBands = [
    { key: '30', label: '0–30 days', color: GREEN }, { key: '60', label: '31–60 days', color: TEAL },
    { key: '90', label: '61–90 days', color: GOLD }, { key: '180', label: '91–180 days', color: '#e0a458' },
    { key: '181', label: 'Over 180 days', color: '#d9534f' },
  ];
  @ViewChild('ageGrid') ageGrid?: AgGridAngular;
  private ageCell = (p: any) => p.node?.rowPinned || !p.value ? null : ({ fontWeight: 'bold', color: p.value > 60 ? '#d9534f' : p.value > 30 ? '#c27c0e' : GREEN }) as any;
  ageCols: ColDef[] = [
    { headerName: 'Item', field: 'item', pinned: 'left', minWidth: 220, flex: 1, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => p.node?.rowPinned ? 'Total' : p.value },
    { headerName: 'Code', field: 'code', width: 95 },
    { headerName: 'Group', field: 'item_group', width: 140 },
    { headerName: 'Category', field: 'category', width: 120 },
    { headerName: 'Stock', field: 'stock', width: 85, type: 'rightAligned', valueFormatter: p => this.num(p.value), cellStyle: { fontWeight: 'bold' },
      headerTooltip: 'Pieces in hand that match the dates and ageing days chosen' },
    { headerName: 'Stock at cost', field: 'stock_cost', width: 120, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Ageing days', field: 'max_age', width: 110, type: 'rightAligned', valueFormatter: p => p.value == null ? '' : p.value + ' d', cellStyle: this.ageCell,
      headerTooltip: 'Age of the oldest piece in hand (days since it came in)' },
    { headerName: 'All stock', field: 'stock_all', width: 90, type: 'rightAligned', valueFormatter: p => this.num(p.value),
      headerTooltip: 'Whole stock in hand of the item, whatever its age' },
    { headerName: 'Avg age', field: 'avg_age', width: 90, type: 'rightAligned', sort: 'desc', valueFormatter: p => p.value == null ? '' : p.value + ' d', cellStyle: this.ageCell,
      headerTooltip: 'Average days the stock in hand has been in the shop (FIFO)' },
    { headerName: '0–30 d', field: 'd30', width: 85, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '', headerTooltip: 'Pieces that came in within the last 30 days' },
    { headerName: '31–60 d', field: 'd60', width: 85, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '' },
    { headerName: '61–90 d', field: 'd90', width: 85, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '' },
    { headerName: '91–180 d', field: 'd180', width: 90, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '' },
    { headerName: '180+ d', field: 'd181', width: 85, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '', cellStyle: p => p.value && !p.node?.rowPinned ? { color: '#d9534f', fontWeight: 'bold' } : null as any },
    { headerName: 'Last purchase', field: 'last_purchase', width: 120, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ? this.dayLabel(p.value) : 'Opening stock') },
    { headerName: 'Last sale', field: 'last_sale', width: 115, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ? this.dayLabel(p.value) : 'Never sold'),
      cellStyle: p => !p.value && !p.node?.rowPinned ? { color: '#d9534f' } : null as any },
    { headerName: 'Days no sale', field: 'days_no_sale', width: 110, type: 'rightAligned', cellStyle: this.ageCell,
      headerTooltip: 'Days since the last sale (or since it came in, if never sold)' },
    { headerName: 'Sold 30 d', field: 'sold30', width: 90, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '', headerTooltip: 'Pieces sold in the last 30 days' },
    { headerName: 'Stock lasts', field: 'days_cover', width: 105, type: 'rightAligned', valueFormatter: p => p.node?.rowPinned ? '' : (p.value == null ? 'no sales' : p.value + ' d'),
      headerTooltip: 'Days the stock lasts at the last 30 days’ selling pace' },
    { headerName: 'Purchase price', field: 'purchase_price', width: 120, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
    { headerName: '61+ d at cost', colId: 'old_cost', width: 115, type: 'rightAligned',
      valueGetter: p => p.node?.rowPinned ? p.data?.old_cost : (Number(p.data?.v90) || 0) + (Number(p.data?.v180) || 0) + (Number(p.data?.v181) || 0), valueFormatter: p => p.value ? this.money(p.value) : '' },
  ];

  applyAgeFilter() {
    const q = this.ageSearch.trim().toLowerCase();
    this.ageView = this.ageing.filter(r => {
      if (this.ageCat && (r.category || 'Other') !== this.ageCat) return false;
      if (q && !(`${r.item} ${r.code} ${r.item_group}`.toLowerCase().includes(q))) return false;
      switch (this.ageFilter) {
        case 'nosale15': return r.days_no_sale >= 15;
        case 'nosale30': return r.days_no_sale >= 30;
        case 'nosale60': return r.days_no_sale >= 60;
        case 'never': return !r.last_sale;
        case 'old60': return (Number(r.d90) || 0) + (Number(r.d180) || 0) + (Number(r.d181) || 0) > 0;
        case 'slow': return r.days_cover == null || r.days_cover > 90;
      }
      return true;
    });
    const v = this.ageView, s = (f: string) => this.sum(v, f), stockCost = s('stock_cost');
    const dead = v.filter(r => r.days_no_sale >= 30), never = v.filter(r => !r.last_sale);
    this.ak = {
      items: v.length, stockCost, v30: s('v30'), v60: s('v60'), v90: s('v90'), v180: s('v180'), v181: s('v181'),
      avgAge: stockCost ? v.reduce((t, r) => t + (Number(r.avg_age) || 0) * (Number(r.stock_cost) || 0), 0) / stockCost : 0,
      deadCost: this.sum(dead, 'stock_cost'), deadItems: dead.length, neverCost: this.sum(never, 'stock_cost'), neverItems: never.length,
    };
    this.ageTotal = [{ item: '', stock: s('stock'), stock_all: s('stock_all'), stock_cost: stockCost, d30: s('d30'), d60: s('d60'), d90: s('d90'), d180: s('d180'), d181: s('d181'),
      sold30: s('sold30'), old_cost: this.ak.v90 + this.ak.v180 + this.ak.v181, avg_age: Math.round(this.ak.avgAge) }];
    setTimeout(() => this.drawCharts(), 50);
  }
  ageValue(key: string): number { return (this.ak as any)['v' + key] || 0; }

  /** Params for the ageing report: the page dates (the day the stock came in; "All stock" sends none) and the ageing days. */
  private ageParams(): any {
    const p: any = this.preset === 'all' ? {} : { from: this.from, to: this.to };
    let min: number | null = null, max: number | null = null;
    if (this.ageDays === 'custom') { min = this.ageMin; max = this.ageMax; }
    else if (this.ageDays) { const [a, b] = this.ageDays.split('-'); min = +a; max = b ? +b : null; }
    if (min != null && min > 0) p.minAge = Math.floor(min);
    if (max != null && max >= 0) p.maxAge = Math.floor(max);
    return p;
  }
  /** Short text of the ageing days chosen, for the headings. */
  get ageDaysLabel(): string {
    if (this.ageDays !== 'custom') return this.ageDays ? this.ageDayOptions.find(o => o.key === this.ageDays)?.label || '' : '';
    const a = this.ageMin, b = this.ageMax;
    return a != null && b != null ? `${a}–${b} days` : a != null ? `${a}+ days` : b != null ? `up to ${b} days` : '';
  }
  setAgeDays() { if (this.ageDays !== 'custom') this.loadTab(); }

  private drawAgeCharts() {
    this.draw('agebands', {
      type: 'bar',
      data: { labels: this.ageBands.map(b => b.label), datasets: [{ label: 'Stock at cost', data: this.ageBands.map(b => this.ageValue(b.key)), backgroundColor: this.ageBands.map(b => b.color), borderRadius: 4 }] },
      options: {
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)} · ${this.pctOf(c.raw, this.ak.stockCost)} of stock` } } },
        scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } },
      },
    });
    // each category's stock at cost split into the age bands (largest categories first)
    const cats = new Map<string, number[]>();
    for (const r of this.ageView) {
      const k = r.category || 'Other', v = cats.get(k) || this.ageBands.map(() => 0);
      this.ageBands.forEach((b, i) => v[i] += Number(r['v' + b.key]) || 0);
      cats.set(k, v);
    }
    const top = [...cats.entries()].sort((a, b) => b[1].reduce((s, x) => s + x, 0) - a[1].reduce((s, x) => s + x, 0)).slice(0, 12);
    this.draw('agecats', {
      type: 'bar',
      data: { labels: top.map(t => this.cut(t[0], 22)),
              datasets: this.ageBands.map((b, i) => ({ label: b.label, data: top.map(t => t[1][i]), backgroundColor: b.color })) },
      options: {
        indexAxis: 'y',
        interaction: { mode: 'index', intersect: false },
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { x: { stacked: true, ticks: { callback: this.moneyTick } }, y: { stacked: true, grid: { display: false } } },
        onClick: (_: any, els: any[]) => { if (els.length) { this.ageCat = top[els[0].index][0]; this.applyAgeFilter(); } },
      },
    });
  }

  // ───────── sales by category / group / brand, per period, with GP % ─────────
  mixRows: any[] = [];         // salesMix rows: period, category, item_group, brand, qty, sales, profit
  mixPrevRows: any[] = [];     // the same for the period just before (split = total)
  mixBy: 'category' | 'item_group' | 'brand' = 'category';
  mixSplit: 'total' | 'month' | 'week' | 'day' = 'total';
  mixCompare = true;
  mixCat = '';
  mixBrand = '';
  mixSearch = '';
  mixCats: string[] = [];
  mixBrands: string[] = [];
  mixPeriods: string[] = [];
  mixView: any[] = [];
  mixTop: any[] = [];   // top 3 for the summary cards (a field: no new array per change detection)
  mixTotal: any[] = [];
  mixCols: ColDef[] = [];
  mk2 = { sales: 0, profit: 0, gp: null as number | null, prevSales: 0, prevGp: null as number | null, rows: 0 };
  @ViewChild('mixGrid') mixGrid?: AgGridAngular;
  readonly mixByOptions = [{ key: 'category', label: 'Category' }, { key: 'item_group', label: 'Group' }, { key: 'brand', label: 'Brand' }];
  readonly mixSplitOptions = [{ key: 'total', label: 'Whole period' }, { key: 'month', label: 'By month' }, { key: 'week', label: 'By week' }, { key: 'day', label: 'By day' }];

  /** Label of the chosen grouping, for headings. */
  get mixByLabel(): string { return this.mixByOptions.find(o => o.key === this.mixBy)?.label || ''; }

  private async loadMix() {
    const range = { from: this.from, to: this.to };
    const [cur, prev] = await Promise.all([
      this.qbizo.report('salesMix', { ...range, split: this.mixSplit }),
      this.mixCompare ? this.qbizo.report('salesMix', { ...this.prevRange(), split: 'total' }) : Promise.resolve(null),
    ]);
    if (!cur.ok) { this.fail(cur); return; }
    this.mixRows = cur.sets![0];
    this.mixPrevRows = prev?.ok ? prev.sets![0] : [];
    this.mixCats = [...new Set(this.mixRows.map(r => r.category))].sort();
    this.mixBrands = [...new Set(this.mixRows.map(r => r.brand))].sort();
    this.mixPeriods = [...new Set(this.mixRows.map(r => r.period as string))].filter(p => p).sort();
    this.applyMix();
  }

  private gp(profit: number, sales: number): number | null { return sales ? profit * 100 / sales : null; }

  applyMix() {
    const q = this.mixSearch.trim().toLowerCase(), by = this.mixBy;
    const keep = (r: any) => (!this.mixCat || r.category === this.mixCat) && (!this.mixBrand || r.brand === this.mixBrand);
    const key = (r: any) => by === 'item_group' ? `${r.category}\u0001${r.item_group}` : r[by];
    const map = new Map<string, any>();
    for (const r of this.mixRows) {
      if (!keep(r)) continue;
      const k = key(r);
      let g = map.get(k);
      if (!g) map.set(k, g = { name: r[by], category: r.category, qty: 0, sales: 0, profit: 0, prev_sales: 0, prev_profit: 0 });
      const s = Number(r.sales) || 0, p = Number(r.profit) || 0;
      g.qty += Number(r.qty) || 0; g.sales += s; g.profit += p;
      if (r.period) { g['s_' + r.period] = (g['s_' + r.period] || 0) + s; g['p_' + r.period] = (g['p_' + r.period] || 0) + p; }
    }
    for (const r of this.mixPrevRows) {
      if (!keep(r)) continue;
      const g = map.get(key(r));
      if (g) { g.prev_sales += Number(r.sales) || 0; g.prev_profit += Number(r.profit) || 0; }
    }
    let rows = [...map.values()];
    if (q) rows = rows.filter(g => `${g.name} ${g.category}`.toLowerCase().includes(q));
    const total = rows.reduce((t, g) => t + g.sales, 0);
    for (const g of rows) {
      g.gp = this.gp(g.profit, g.sales);
      g.share = total ? g.sales * 100 / total : null;
      g.prev_gp = this.gp(g.prev_profit, g.prev_sales);
      g.growth = g.prev_sales ? (g.sales - g.prev_sales) * 100 / g.prev_sales : null;
      g.gp_change = g.gp != null && g.prev_gp != null ? g.gp - g.prev_gp : null;
      for (const p of this.mixPeriods) g['g_' + p] = this.gp(g['p_' + p] || 0, g['s_' + p] || 0);
    }
    rows.sort((a, b) => b.sales - a.sales);
    this.mixView = rows;
    this.mixTop = rows.slice(0, 3);
    const t: any = { name: '', category: '', qty: this.sum(rows, 'qty'), sales: total, profit: this.sum(rows, 'profit'), share: 100,
      prev_sales: this.sum(rows, 'prev_sales'), prev_profit: this.sum(rows, 'prev_profit') };
    t.gp = this.gp(t.profit, t.sales); t.prev_gp = this.gp(t.prev_profit, t.prev_sales);
    t.growth = t.prev_sales ? (t.sales - t.prev_sales) * 100 / t.prev_sales : null;
    t.gp_change = t.gp != null && t.prev_gp != null ? t.gp - t.prev_gp : null;
    for (const p of this.mixPeriods) { t['s_' + p] = this.sum(rows, 's_' + p); t['p_' + p] = this.sum(rows, 'p_' + p); t['g_' + p] = this.gp(t['p_' + p], t['s_' + p]); }
    this.mixTotal = [t];
    this.mk2 = { sales: t.sales, profit: t.profit, gp: t.gp, prevSales: t.prev_sales, prevGp: t.prev_gp, rows: rows.length };
    this.mixCols = this.buildMixCols();
    setTimeout(() => this.drawCharts(), 50);
  }

  // ───────── Sales by supplier (route qbizo-supplier-sales, tab 'suppliers'; Qbizo report supplierSales) ─────────
  supRows: any[] = [];          // set 1: one row per supplier and item
  supPrevRows: any[] = [];      // the same for the period just before
  private supBills = new Map<number, number>();   // set 2: bills per supplier
  supCompare = true;
  supCat = '';
  supSearch = '';
  supCats: string[] = [];
  supView: any[] = [];
  supTop: any[] = [];
  supTotal: any[] = [];
  supCols: ColDef[] = [];
  sk = { sales: 0, profit: 0, gp: null as number | null, prevSales: 0, prevGp: null as number | null, suppliers: 0, items: 0, top3: null as number | null };
  supOpen: any = null;          // supplier shown in the products modal
  supItems: any[] = [];
  supItemTotal: any[] = [];
  @ViewChild('supGrid') supGrid?: AgGridAngular;
  @ViewChild('supItemGrid') supItemGrid?: AgGridAngular;

  private async loadSuppliers() {
    const [cur, prev] = await Promise.all([
      this.qbizo.report('supplierSales', { from: this.from, to: this.to }),
      this.supCompare ? this.qbizo.report('supplierSales', this.prevRange()) : Promise.resolve(null),
    ]);
    if (!cur.ok) { this.fail(cur); return; }
    this.supRows = cur.sets![0];
    this.supBills = new Map((cur.sets![1] || []).map((b: any) => [Number(b.supplier_id), Number(b.bills)] as [number, number]));
    this.supPrevRows = prev?.ok ? prev.sets![0] : [];
    this.supCats = [...new Set(this.supRows.map(r => r.category as string))].sort();
    this.applySuppliers();
  }

  /** Supplier totals from the item rows (category filter, search on supplier or item), share of sales and profit, previous period. */
  applySuppliers() {
    const q = this.supSearch.trim().toLowerCase();
    const keep = (r: any) => !this.supCat || r.category === this.supCat;
    const map = new Map<number, any>();
    for (const r of this.supRows) {
      if (!keep(r)) continue;
      const id = Number(r.supplier_id);
      let g = map.get(id);
      if (!g) map.set(id, g = { supplier_id: id, supplier: r.supplier, phone: r.phone, items: 0, qty: 0, sales: 0, profit: 0, prev_sales: 0, prev_profit: 0, find: '' });
      g.items++; g.qty += Number(r.qty) || 0; g.sales += Number(r.sales) || 0; g.profit += Number(r.profit) || 0;
      g.find += ` ${r.item} ${r.code}`;
    }
    for (const r of this.supPrevRows) {
      if (!keep(r)) continue;
      const g = map.get(Number(r.supplier_id));
      if (g) { g.prev_sales += Number(r.sales) || 0; g.prev_profit += Number(r.profit) || 0; }
    }
    let rows = [...map.values()];
    if (q) rows = rows.filter(g => `${g.supplier} ${g.find}`.toLowerCase().includes(q));
    const total = rows.reduce((t, g) => t + g.sales, 0), totalProfit = rows.reduce((t, g) => t + g.profit, 0);
    for (const g of rows) {
      g.gp = this.gp(g.profit, g.sales);
      g.share = total ? g.sales * 100 / total : null;
      g.profit_share = totalProfit ? g.profit * 100 / totalProfit : null;
      g.bills = this.supCat ? null : (this.supBills.get(g.supplier_id) ?? null);   // bills are counted per supplier, not per category
      g.prev_gp = this.gp(g.prev_profit, g.prev_sales);
      g.growth = g.prev_sales ? (g.sales - g.prev_sales) * 100 / g.prev_sales : null;
      g.gp_change = g.gp != null && g.prev_gp != null ? g.gp - g.prev_gp : null;
    }
    rows.sort((a, b) => b.sales - a.sales);
    this.supView = rows;
    this.supTop = rows.slice(0, 3);
    const t: any = { supplier: `Total (${rows.length})`, items: this.sum(rows, 'items'), qty: this.sum(rows, 'qty'), sales: total, profit: totalProfit,
      share: 100, profit_share: 100, prev_sales: this.sum(rows, 'prev_sales'), prev_profit: this.sum(rows, 'prev_profit') };
    t.gp = this.gp(t.profit, t.sales); t.prev_gp = this.gp(t.prev_profit, t.prev_sales);
    t.growth = t.prev_sales ? (t.sales - t.prev_sales) * 100 / t.prev_sales : null;
    t.gp_change = t.gp != null && t.prev_gp != null ? t.gp - t.prev_gp : null;
    this.supTotal = [t];
    this.sk = { sales: total, profit: totalProfit, gp: t.gp, prevSales: t.prev_sales, prevGp: t.prev_gp, suppliers: rows.length, items: t.items,
      top3: total ? this.sum(this.supTop, 'sales') * 100 / total : null };
    this.supCols = this.buildSupCols();
    setTimeout(() => this.drawCharts(), 50);
  }

  private buildSupCols(): ColDef[] {
    const pinned = (p: any) => p.node?.rowPinned;
    const cols: ColDef[] = [
      { headerName: 'Supplier', field: 'supplier', pinned: 'left', minWidth: 200, flex: 1, cellStyle: { fontWeight: 'bold' },
        tooltipValueGetter: (p: any) => pinned(p) ? '' : 'Click to see the products' },
      { headerName: 'Items', field: 'items', width: 80, type: 'rightAligned', headerTooltip: 'Items of this supplier sold in the period' },
      { headerName: 'Qty', field: 'qty', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.num(p.value) },
      { headerName: 'Bills', field: 'bills', width: 80, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? (pinned(p) ? '' : '–') : this.num(p.value),
        headerTooltip: 'Bills with this supplier\'s items (not split by category)' },
      { headerName: 'Sales', field: 'sales', width: 115, type: 'rightAligned', sort: 'desc', valueFormatter: (p: any) => this.money(p.value), cellStyle: { fontWeight: 'bold' } },
      { headerName: 'Share', field: 'share', width: 80, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), headerTooltip: 'Share of sales' },
      { headerName: 'Profit', field: 'profit', width: 110, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
      { headerName: 'GP %', field: 'gp', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), cellStyle: this.mixGpStyle },
      { headerName: 'Profit share', field: 'profit_share', width: 105, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), headerTooltip: 'Share of profit' },
    ];
    if (this.supCompare) cols.push({ headerName: 'Previous period', children: [
      { headerName: 'Sales', field: 'prev_sales', width: 110, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
      { headerName: 'Change', field: 'growth', width: 90, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? '' : (p.value > 0 ? '+' : '') + Number(p.value).toFixed(1) + '%',
        cellStyle: (p: any) => p.value == null || pinned(p) ? null as any : { color: p.value < 0 ? '#c0392b' : '#07533D' } },
      { headerName: 'GP %', field: 'prev_gp', width: 80, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value) },
      { headerName: 'GP change', field: 'gp_change', width: 95, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? '' : (p.value > 0 ? '+' : '') + Number(p.value).toFixed(1) + ' pts',
        cellStyle: (p: any) => p.value == null || pinned(p) ? null as any : { color: p.value < 0 ? '#c0392b' : '#07533D' } },
    ] } as any);
    return cols;
  }

  supRowStyle = (p: any): any => p.node.rowPinned ? { background: TEAL, color: '#fff', fontWeight: 'bold' } : { cursor: 'pointer' };
  onSupRow(e: RowClickedEvent) { if (!e.node.rowPinned) this.showSupplier(e.data); }

  /** Products modal: the supplier's items (category filter kept) with sales, share, profit, GP %, prices and stock now. */
  showSupplier(g: any) {
    const id = Number(g.supplier_id);
    const prev = new Map<string, number>();
    for (const r of this.supPrevRows) if (Number(r.supplier_id) === id) prev.set(String(r.item_id), (prev.get(String(r.item_id)) || 0) + (Number(r.sales) || 0));
    const rows = this.supRows.filter(r => Number(r.supplier_id) === id && (!this.supCat || r.category === this.supCat)).map(r => {
      const sales = Number(r.sales) || 0, profit = Number(r.profit) || 0, qty = Number(r.qty) || 0, ps = prev.get(String(r.item_id)) ?? null;
      return { ...r, gp: this.gp(profit, sales), share: g.sales ? sales * 100 / g.sales : null, avg_price: qty ? sales / qty : null,
        prev_sales: ps, growth: ps ? (sales - ps) * 100 / ps : null };
    }).sort((a, b) => (Number(b.sales) || 0) - (Number(a.sales) || 0));
    this.supOpen = g;
    this.supItems = rows;
    const t: any = { item: `Total (${rows.length} items)`, qty: this.sum(rows, 'qty'), sales: this.sum(rows, 'sales'), profit: this.sum(rows, 'profit'), share: 100,
      prev_sales: this.sum(rows, 'prev_sales') };
    t.gp = this.gp(t.profit, t.sales);
    t.growth = t.prev_sales ? (t.sales - t.prev_sales) * 100 / t.prev_sales : null;
    this.supItemTotal = [t];
    $('#qbSupModal').modal('show');
  }

  supItemCols: ColDef[] = [
    { headerName: 'Item', field: 'item', pinned: 'left', minWidth: 220, flex: 1, cellStyle: { fontWeight: 'bold' },
      tooltipValueGetter: (p: any) => p.node?.rowPinned ? '' : `${p.data?.item} · ${p.data?.code} — click to open in Items & Stock` },
    { headerName: 'Code', field: 'code', width: 95 },
    { headerName: 'Category', field: 'category', width: 120 },
    { headerName: 'Group', field: 'item_group', width: 120 },
    { headerName: 'Brand', field: 'brand', width: 110 },
    { headerName: 'Qty', field: 'qty', width: 75, type: 'rightAligned', valueFormatter: (p: any) => this.num(p.value) },
    { headerName: 'Sales', field: 'sales', width: 105, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value), cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Share', field: 'share', width: 75, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), headerTooltip: 'Share of this supplier\'s sales' },
    { headerName: 'Profit', field: 'profit', width: 100, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
    { headerName: 'GP %', field: 'gp', width: 75, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), cellStyle: (p: any) => this.mixGpStyle(p) },
    { headerName: 'Avg sold at', field: 'avg_price', width: 100, type: 'rightAligned', valueFormatter: (p: any) => p.node?.rowPinned ? '' : this.money2(p.value),
      headerTooltip: 'Sales ÷ qty, after discounts' },
    { headerName: 'Cost', field: 'purchase_price', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.money2(p.value), headerTooltip: 'Purchase price (price list)' },
    { headerName: 'Price', field: 'sell_price', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.money2(p.value), headerTooltip: 'Selling price (price list)' },
    { headerName: 'Stock now', field: 'stock', width: 90, type: 'rightAligned', valueFormatter: (p: any) => this.num(p.value),
      cellStyle: (p: any) => !p.node?.rowPinned && Number(p.value) <= 0 ? { color: '#c0392b' } : null as any },
    { headerName: 'Prev sales', field: 'prev_sales', width: 100, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
    { headerName: 'Change', field: 'growth', width: 85, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? '' : (p.value > 0 ? '+' : '') + Number(p.value).toFixed(1) + '%',
      cellStyle: (p: any) => p.value == null || p.node?.rowPinned ? null as any : { color: p.value < 0 ? '#c0392b' : '#07533D' } },
  ];

  onSupItemRow(e: RowClickedEvent) {
    if (e.node.rowPinned) return;
    $('#qbSupModal').modal('hide');
    this.router.navigate(['/qbizo-items'], { queryParams: { q: e.data.code } });
  }
  supItemsReady(e: any) { setTimeout(() => e.api.sizeColumnsToFit(), 350); }

  private drawSupCharts() {
    const top = this.supView.slice(0, 15);
    this.draw('supbar', {
      type: 'bar',
      data: {
        labels: top.map(g => this.cut(g.supplier, 18)),
        datasets: [
          { type: 'bar', label: 'Sales', data: top.map(g => g.sales), backgroundColor: GREEN, borderRadius: 4, order: 2, yAxisID: 'y' },
          ...(this.supCompare ? [{ type: 'bar', label: 'Previous period', data: top.map(g => g.prev_sales), backgroundColor: '#c9d8d3', borderRadius: 4, order: 3, yAxisID: 'y' }] : []),
          { type: 'line', label: 'GP %', data: top.map(g => g.gp), borderColor: GOLD, backgroundColor: GOLD, pointRadius: 4, showLine: false, order: 1, yAxisID: 'y2' },
        ],
      },
      options: {
        interaction: { mode: 'index', intersect: false },
        onClick: (_: any, els: any[]) => { if (els.length) this.showSupplier(top[els[0].index]); },
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => c.dataset.yAxisID === 'y2' ? ` GP: ${this.gpText(c.raw)}` : ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, y2: { position: 'right', beginAtZero: true, grid: { display: false }, ticks: { callback: (v: any) => v + '%' } }, x: { grid: { display: false } } },
      },
    });
    const head = this.supView.slice(0, 8), rest = this.supView.slice(8);
    const parts = [...head.map(g => ({ name: g.supplier, sales: g.sales })), ...(rest.length ? [{ name: `Others (${rest.length})`, sales: this.sum(rest, 'sales') }] : [])];
    this.draw('supshare', {
      type: 'doughnut',
      data: { labels: parts.map(p => this.cut(p.name, 22)), datasets: [{ data: parts.map(p => p.sales), backgroundColor: PALETTE, borderWidth: 1 }] },
      options: {
        cutout: '55%',
        onClick: (_: any, els: any[]) => { if (els.length && els[0].index < head.length) this.showSupplier(head[els[0].index]); },
        plugins: { legend: { position: 'right' }, tooltip: { callbacks: { label: (c: any) => ` ${c.label}: ${this.money(c.raw)} (${this.gpText(this.sk.sales ? c.raw * 100 / this.sk.sales : null)})` } } },
      },
    });
  }

  gpText = (v: any) => v == null ? '' : Number(v).toFixed(1) + '%';
  private mixGpStyle = (p: any) => p.value == null || p.node?.rowPinned ? null as any
    : ({ fontWeight: 'bold', color: p.value < 10 ? '#d9534f' : p.value < 25 ? '#c27c0e' : GREEN });
  private chgStyle = (p: any) => p.value == null || p.node?.rowPinned ? null as any : ({ color: p.value < 0 ? '#d9534f' : GREEN });
  /** "Dec 2026", "w/c 30 Nov" or "22 Dec" for a period key. */
  mixPeriodLabel(p: string): string {
    if (this.mixSplit === 'month') { const d = new Date(p + '-01T00:00:00'); return d.toLocaleDateString('en-IN', { month: 'short', year: 'numeric' }); }
    return (this.mixSplit === 'week' ? 'w/c ' : '') + this.dayShort(p);
  }

  private buildMixCols(): ColDef[] {
    const cols: ColDef[] = [
      { headerName: this.mixByLabel, field: 'name', pinned: 'left', minWidth: 180, flex: 1, cellStyle: { fontWeight: 'bold' },
        valueFormatter: (p: any) => p.node?.rowPinned ? 'Total' : p.value },
    ];
    if (this.mixBy === 'item_group') cols.push({ headerName: 'Category', field: 'category', width: 130 });
    cols.push(
      { headerName: 'Qty', field: 'qty', width: 80, type: 'rightAligned', valueFormatter: (p: any) => this.num(p.value) },
      { headerName: 'Sales', field: 'sales', width: 115, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value), cellStyle: { fontWeight: 'bold' } },
      { headerName: 'Share', field: 'share', width: 80, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value) },
      { headerName: 'Profit', field: 'profit', width: 110, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
      { headerName: 'GP %', field: 'gp', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), cellStyle: this.mixGpStyle,
        headerTooltip: 'Profit ÷ sales × 100 (sales after discounts)' },
    );
    if (this.mixCompare) cols.push({ headerName: 'Previous period', children: [
      { headerName: 'Sales', field: 'prev_sales', width: 110, type: 'rightAligned', valueFormatter: (p: any) => p.value ? this.money(p.value) : '' },
      { headerName: 'Change', field: 'growth', width: 90, type: 'rightAligned', cellStyle: this.chgStyle,
        valueFormatter: (p: any) => p.value == null ? '' : (p.value > 0 ? '+' : '') + p.value.toFixed(1) + '%' },
      { headerName: 'GP %', field: 'prev_gp', width: 80, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value) },
      { headerName: 'GP change', field: 'gp_change', width: 95, type: 'rightAligned', cellStyle: this.chgStyle, headerTooltip: 'GP % now − GP % in the previous period (points)',
        valueFormatter: (p: any) => p.value == null ? '' : (p.value > 0 ? '+' : '') + p.value.toFixed(1) + ' pts' },
    ] } as any);
    for (const per of this.mixPeriods) cols.push({ headerName: this.mixPeriodLabel(per), children: [
      { headerName: 'Sales', field: 's_' + per, width: 105, type: 'rightAligned', valueFormatter: (p: any) => p.value ? this.money(p.value) : '' },
      { headerName: 'GP %', field: 'g_' + per, width: 75, type: 'rightAligned', valueFormatter: (p: any) => this.gpText(p.value), cellStyle: this.mixGpStyle },
    ] } as any);
    return cols;
  }

  private drawMixCharts() {
    const top = this.mixView.slice(0, 15);
    this.draw('mixbar', {
      type: 'bar',
      data: {
        labels: top.map(g => this.cut(g.name, 20)),
        datasets: [
          { type: 'bar', label: 'Sales', data: top.map(g => g.sales), backgroundColor: GREEN, borderRadius: 4, order: 2, yAxisID: 'y' },
          ...(this.mixCompare ? [{ type: 'bar', label: 'Previous period', data: top.map(g => g.prev_sales), backgroundColor: '#c9d8d3', borderRadius: 4, order: 3, yAxisID: 'y' }] : []),
          { type: 'line', label: 'GP %', data: top.map(g => g.gp), borderColor: GOLD, backgroundColor: GOLD, pointRadius: 4, showLine: false, order: 1, yAxisID: 'y2' },
        ],
      },
      options: {
        interaction: { mode: 'index', intersect: false },
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => c.dataset.yAxisID === 'y2' ? ` GP: ${this.gpText(c.raw)}` : ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
        scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, y2: { position: 'right', beginAtZero: true, grid: { display: false }, ticks: { callback: (v: any) => v + '%' } }, x: { grid: { display: false } } },
      },
    });
    if (!this.mixPeriods.length) return;
    const lines = this.mixView.slice(0, 6);
    this.draw('mixtrend', {
      type: 'line',
      data: {
        labels: this.mixPeriods.map(p => this.mixPeriodLabel(p)),
        datasets: lines.map((g, i) => ({ label: this.cut(g.name, 20), data: this.mixPeriods.map(p => g['g_' + p]), borderColor: PALETTE[i], backgroundColor: PALETTE[i], tension: .3, spanGaps: true })),
      },
      options: {
        interaction: { mode: 'index', intersect: false },
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.gpText(c.raw)} GP · ${this.money(lines[c.datasetIndex]['s_' + this.mixPeriods[c.dataIndex]] || 0)}` } } },
        scales: { y: { ticks: { callback: (v: any) => v + '%' } }, x: { grid: { display: false } } },
      },
    });
  }

  // ───────── weekly offer picker (stock ageing data → items per group that can take this week's offer) ─────────
  offRows: any[] = [];          // ageing rows (all stock in hand)
  offPct = 30;                  // this week's offer %
  /** Items that could take this bigger offer are left out (kept for that week); 0 = no limit. Default: offer + 20. */
  offUpTo = 50;
  readonly offUpToOptions = [20, 25, 30, 40, 50, 60, 70, 80];
  offKeep = 5;                  // profit to keep after the offer, % of the offer price
  offPerGroup = 10;             // picks per category (or group)
  /** Pick the best items of each category (default) or of each item group. */
  offBy: 'category' | 'item_group' = 'category';
  get offByLabel(): string { return this.offBy === 'category' ? 'category' : 'group'; }
  setOffBy(b: 'category' | 'item_group') { this.offBy = b; this.offPerGroup = b === 'category' ? 10 : 3; this.applyOffers(); }
  offMinAge = 30;               // only stock at least this old (avg age, days)
  offCat = '';
  offShow: 'picks' | 'eligible' | 'lower' | 'bigger' = 'picks';
  offSearch = '';
  offCats: string[] = [];
  offAll: any[] = [];           // every scored item (eligible or not)
  offView: any[] = [];
  offTotal: any[] = [];
  ok2 = { picks: 0, groups: 0, eligible: 0, lower: 0, bigger: 0, cost: 0, offerValue: 0, profit: 0 };

  /** A new offer %: the "leave for a bigger offer" level moves to offer + 20 (none above 80). */
  offPctChanged() {
    const p = Number(this.offPct) || 0;
    this.offUpTo = p + 20 <= 80 ? p + 20 : 0;
    if (this.offShow === 'bigger' && !this.offUpTo) this.offShow = 'picks';
    this.applyOffers();
  }
  @ViewChild('offGrid') offGrid?: AgGridAngular;

  private async loadOffers() {
    const r = await this.qbizo.report('ageing', {});
    if (!r.ok) { this.fail(r); return; }
    this.offRows = r.sets![0];
    this.offCats = [...new Set(this.offRows.map(m => m.category || 'Other'))].sort();
    this.applyOffers();
  }

  /** Scores the stock for this week's offer. Offer price = selling × (1 − offer %); an item qualifies when the offer
   *  price still keeps offKeep % profit over the purchase price. Per group the best-scored ones are the picks. */
  applyOffers() {
    const d = Math.min(Math.max(Number(this.offPct) || 0, 1), 90) / 100;
    const up = Number(this.offUpTo) > Number(this.offPct) ? Number(this.offUpTo) / 100 : 0;   // 0 = no upper limit
    const k = Math.min(Math.max(Number(this.offKeep) || 0, 0), 50) / 100;
    const q = this.offSearch.trim().toLowerCase();
    const items = this.offRows.filter(r => {
      const cost = Number(r.purchase_price) || 0, sell = Number(r.sell_price) || 0;
      if (cost <= 0 || sell <= cost || !(Number(r.stock) > 0)) return false;
      if ((Number(r.avg_age) || 0) < (Number(this.offMinAge) || 0)) return false;
      if (this.offCat && (r.category || 'Other') !== this.offCat) return false;
      return !q || `${r.item} ${r.code} ${r.item_group}`.toLowerCase().includes(q);
    });
    // biggest stock value per group, to compare items of the same group
    const maxCost = new Map<string, number>();
    const keyOf = (r: any) => (this.offBy === 'category' ? r.category : r.item_group) || 'Other';
    for (const r of items) { const g = keyOf(r); maxCost.set(g, Math.max(maxCost.get(g) || 0, Number(r.stock_cost) || 0)); }
    const scored = items.map(r => {
      const cost = Number(r.purchase_price), sell = Number(r.sell_price), g = keyOf(r);
      const offer = Math.round(sell * (1 - d) * 100) / 100;
      const after = offer - cost;
      const maxOff = Math.max(0, 1 - cost / (sell * (1 - k)));          // the most this item can take keeping k
      const age = Math.min((Number(r.avg_age) || 0) / 180, 1);
      const slow = !(Number(r.sold30) > 0) ? 1 : Math.min((Number(r.days_cover) || 0) / 180, 1);
      const value = (maxCost.get(g) || 0) > 0 ? (Number(r.stock_cost) || 0) / maxCost.get(g)! : 0;
      const fit = maxOff >= d ? 1 - Math.min((maxOff - d) / 0.3, 1) : 0;   // margin just above the offer = best use of it
      return {
        ...r, item_group: r.item_group || 'Other', category: r.category || 'Other', pick_key: g, offer_price: offer, profit_after: after, margin_after: offer ? after * 100 / offer : null,
        gp: sell ? (sell - cost) * 100 / sell : null, max_off: Math.floor(maxOff * 20) * 5,
        max_off_exact: maxOff, eligible: maxOff >= d && (!up || maxOff < up), bigger: !!up && maxOff >= up, score: Math.round(age * 35 + slow * 25 + value * 20 + fit * 20),
        offer_stock: offer * (Number(r.stock) || 0), profit_stock: after * (Number(r.stock) || 0), pick: 0,
      };
    });
    const byGroup = new Map<string, any[]>();
    for (const r of scored) if (r.eligible) (byGroup.get(r.pick_key) || byGroup.set(r.pick_key, []).get(r.pick_key)!).push(r);
    const per = Math.max(1, Number(this.offPerGroup) || 3);
    for (const list of byGroup.values()) list.sort((a, b) => b.score - a.score).forEach((r, i) => r.pick = i < per ? i + 1 : 0);
    this.offAll = scored;
    const picks = scored.filter(r => r.pick > 0), eligible = scored.filter(r => r.eligible);
    const lower = scored.filter(r => r.max_off_exact < d && r.max_off >= 5);
    const bigger = scored.filter(r => r.bigger);
    const view = this.offShow === 'picks' ? picks : this.offShow === 'eligible' ? eligible : this.offShow === 'bigger' ? bigger : lower;
    view.sort((a, b) => a.pick_key.localeCompare(b.pick_key) || (a.pick || 99) - (b.pick || 99) || b.score - a.score);
    this.offView = view;
    const s = (f: string) => this.sum(view, f);
    this.offTotal = [{ item: '', stock: s('stock'), stock_cost: s('stock_cost'), offer_stock: s('offer_stock'), profit_stock: s('profit_stock') }];
    this.ok2 = { picks: picks.length, groups: new Set(picks.map(r => r.pick_key)).size, eligible: eligible.length, lower: lower.length, bigger: bigger.length,
      cost: this.sum(picks, 'stock_cost'), offerValue: this.sum(picks, 'offer_stock'), profit: this.sum(picks, 'profit_stock') };
    setTimeout(() => this.drawCharts(), 50);
  }

  offCols: ColDef[] = [
    { headerName: '#', field: 'pick', width: 60, pinned: 'left', valueFormatter: (p: any) => p.node?.rowPinned ? '' : p.value ? '★ ' + p.value : '',
      cellStyle: (p: any) => p.value ? { color: GOLD_DARK, fontWeight: 'bold' } : null as any, headerTooltip: 'Pick number within its category (or group)' },
    { headerName: 'Item', field: 'item', pinned: 'left', minWidth: 210, flex: 1, cellStyle: { fontWeight: 'bold' }, valueFormatter: (p: any) => p.node?.rowPinned ? 'Total' : p.value },
    { headerName: 'Code', field: 'code', width: 90 },
    { headerName: 'Group', field: 'item_group', width: 130 },
    { headerName: 'Category', field: 'category', width: 115 },
    { headerName: 'Stock', field: 'stock', width: 75, type: 'rightAligned', valueFormatter: (p: any) => this.num(p.value) },
    { headerName: 'Cost', field: 'purchase_price', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.money2(p.value) },
    { headerName: 'Price', field: 'sell_price', width: 85, type: 'rightAligned', valueFormatter: (p: any) => this.money2(p.value) },
    { headerName: 'GP %', field: 'gp', width: 75, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? '' : p.value.toFixed(1) + '%' },
    { headerName: 'Offer price', field: 'offer_price', width: 100, type: 'rightAligned', valueFormatter: (p: any) => this.money2(p.value),
      cellStyle: { fontWeight: 'bold', color: GREEN }, headerTooltip: 'Price after this week\'s offer %' },
    { headerName: 'Profit / pc', field: 'profit_after', width: 95, type: 'rightAligned', valueFormatter: (p: any) => this.money2(p.value),
      cellStyle: (p: any) => p.value < 0 ? { color: '#d9534f', fontWeight: 'bold' } : null as any, headerTooltip: 'Offer price − purchase price' },
    { headerName: 'Margin after', field: 'margin_after', width: 100, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? '' : p.value.toFixed(1) + '%',
      cellStyle: (p: any) => p.value == null || p.node?.rowPinned ? null as any : { color: p.value < 0 ? '#d9534f' : p.value < 10 ? '#c27c0e' : GREEN, fontWeight: 'bold' } },
    { headerName: 'Max off', field: 'max_off', width: 80, type: 'rightAligned', valueFormatter: (p: any) => p.node?.rowPinned ? '' : p.value + '%',
      headerTooltip: 'Biggest offer (5% steps) that still keeps the profit you set' },
    { headerName: 'Avg age', field: 'avg_age', width: 85, type: 'rightAligned', valueFormatter: (p: any) => p.value == null ? '' : p.value + ' d', cellStyle: this.ageCell },
    { headerName: 'Days no sale', field: 'days_no_sale', width: 105, type: 'rightAligned', cellStyle: this.ageCell },
    { headerName: 'Sold 30 d', field: 'sold30', width: 85, type: 'rightAligned', valueFormatter: (p: any) => p.value ? this.num(p.value) : '' },
    { headerName: 'Stock at cost', field: 'stock_cost', width: 115, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
    { headerName: 'Stock at offer', field: 'offer_stock', width: 115, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value),
      headerTooltip: 'Takings if the whole stock sells at the offer price' },
    { headerName: 'Profit on stock', field: 'profit_stock', width: 115, type: 'rightAligned', valueFormatter: (p: any) => this.money(p.value) },
    { headerName: 'Score', field: 'score', width: 75, type: 'rightAligned', headerTooltip: 'Age 35 + slow selling 25 + stock value in the category / group 20 + margin close to the offer 20' },
  ];

  /** Plain-text offer list (picks), for WhatsApp or the shop team. */
  async copyOffers() {
    const picks = this.offAll.filter(r => r.pick > 0).sort((a, b) => a.pick_key.localeCompare(b.pick_key) || a.pick - b.pick);
    let text = `Offer ${this.offPct}% off — ${picks.length} items\n`, g = '';
    for (const r of picks) {
      if (r.pick_key !== g) { g = r.pick_key; text += `\n${g}\n`; }
      text += `• ${String(r.item).trim()} (${r.code}) ${this.money2(r.sell_price)} → ${this.money2(r.offer_price)} · stock ${this.num(r.stock)}\n`;
    }
    try { await navigator.clipboard.writeText(text.trim()); this.snack.showSuccess('Offer list copied'); }
    catch { this.snack.showError('Could not copy the list'); }
  }

  private drawOfferCharts() {
    const groups = new Map<string, number>();
    for (const r of this.offAll) if (r.pick > 0) groups.set(r.pick_key, (groups.get(r.pick_key) || 0) + (Number(r.stock_cost) || 0));
    const top = [...groups.entries()].sort((a, b) => b[1] - a[1]).slice(0, 15);
    this.draw('offgroups', {
      type: 'bar',
      data: { labels: top.map(t => this.cut(t[0], 22)), datasets: [{ label: 'Picked stock at cost', data: top.map(t => t[1]), backgroundColor: GOLD, borderRadius: 4 }] },
      options: { indexAxis: 'y', plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)}` } } },
        scales: { x: { ticks: { callback: this.moneyTick } }, y: { grid: { display: false } } } },
    });
  }

  // ───────── purchase forecast (sales pace → days the stock lasts → what to buy) ─────────
  forecast: any[] = [];
  fcBase: any[] = [];
  fcView: any[] = [];
  fcTotal: any[] = [];
  fcCats: string[] = [];
  fcSuppliers: string[] = [];
  fcCat = '';
  fcSupplier = '';
  fcFilter = 'buy';    // buy | out | now | low | ok | over | nosale | all
  fcSearch = '';
  fcDays = 30;         // averaging period sent to Qbizo
  fcCover = 30;        // days of stock to buy for
  fcLead = 7;          // "reorder now" when stock runs out within this many days
  fk = { selling: 0, out: 0, now: 0, low: 0, over: 0, buyItems: 0, buyQty: 0, buyCost: 0 };
  readonly fcStatuses = [
    { key: 'out', label: 'Out of stock', color: '#d9534f' }, { key: 'now', label: 'Reorder now', color: '#e8806b' },
    { key: 'low', label: 'Low', color: GOLD }, { key: 'ok', label: 'OK', color: GREEN },
    { key: 'over', label: 'Overstock', color: TEAL }, { key: 'nosale', label: 'No sales', color: '#999' },
  ];
  @ViewChild('fcGrid') fcGrid?: AgGridAngular;
  fcCols: ColDef[] = [
    { headerName: 'Item', field: 'item', pinned: 'left', minWidth: 220, flex: 1, cellStyle: { fontWeight: 'bold' }, valueFormatter: p => p.node?.rowPinned ? 'Total' : p.value },
    { headerName: 'Status', field: 'status_label', width: 115, cellStyle: p => p.node?.rowPinned ? null as any : ({ fontWeight: 'bold', color: this.fcStatuses.find(s => s.key === p.data?.status)?.color }) as any },
    { headerName: 'Code', field: 'code', width: 95 },
    { headerName: 'Group', field: 'item_group', width: 130 },
    { headerName: 'Category', field: 'category', width: 115 },
    { headerName: 'Stock', field: 'stock', width: 80, type: 'rightAligned', valueFormatter: p => this.num(p.value), cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Sold', field: 'sold', width: 75, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '', headerTooltip: 'Pieces sold (less returns) in the averaging period' },
    { headerName: 'Avg / day', field: 'avg_daily', width: 90, type: 'rightAligned', valueFormatter: p => p.node?.rowPinned || !p.value ? '' : Number(p.value).toFixed(2) },
    { headerName: 'Days left', field: 'days_left', width: 95, type: 'rightAligned', sort: 'asc',
      valueFormatter: p => p.node?.rowPinned ? '' : (p.value == null ? '—' : p.value + ' d'), headerTooltip: 'Days the stock in hand lasts at the average selling pace',
      cellStyle: p => p.node?.rowPinned || p.value == null ? null as any : ({ fontWeight: 'bold', color: p.value <= this.fcLead ? '#d9534f' : p.value <= this.fcCover ? '#c27c0e' : GREEN }) as any },
    { headerName: 'Runs out', field: 'runout_date', width: 110, valueFormatter: p => p.node?.rowPinned || !p.value ? '' : this.dayLabel(p.value) },
    { headerName: 'Suggested qty', field: 'buy_qty', width: 115, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '',
      cellStyle: { fontWeight: 'bold', color: GREEN }, headerTooltip: 'Pieces to buy so stock covers the target days' },
    { headerName: 'Purchase price', field: 'purchase_price', width: 115, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
    { headerName: 'Buy cost', field: 'buy_cost', width: 105, type: 'rightAligned', valueFormatter: p => p.value ? this.money(p.value) : '' },
    { headerName: 'Supplier', field: 'supplier', width: 170 },
    { headerName: 'Last purchase', field: 'last_purchase', width: 115, valueFormatter: p => p.node?.rowPinned || !p.value ? '' : this.dayLabel(p.value) },
    { headerName: 'Last qty', field: 'last_purchase_qty', width: 80, type: 'rightAligned', valueFormatter: p => p.value ? this.num(p.value) : '' },
    { headerName: 'Last sale', field: 'last_sale', width: 110, valueFormatter: p => p.node?.rowPinned ? '' : (p.value ? this.dayLabel(p.value) : 'Never sold') },
    { headerName: 'Sell price', field: 'sell_price', width: 95, type: 'rightAligned', valueFormatter: p => this.money2(p.value) },
  ];

  /** Works out each item's status and suggested quantity from the targets, then filters and totals. */
  applyForecast() {
    const cover = Math.max(1, Number(this.fcCover) || 30), lead = Math.max(0, Number(this.fcLead) || 0);
    for (const r of this.forecast) {
      const avg = Number(r.avg_daily) || 0, stock = Number(r.stock) || 0;
      r.status = !avg ? 'nosale' : stock <= 0 ? 'out' : r.days_left <= lead ? 'now' : r.days_left <= cover ? 'low' : r.days_left > cover * 3 ? 'over' : 'ok';
      r.status_label = this.fcStatuses.find(s => s.key === r.status)!.label;
      r.buy_qty = avg ? Math.max(0, Math.ceil(avg * cover - Math.max(stock, 0))) : 0;
      r.buy_cost = r.buy_qty * (Number(r.purchase_price) || 0);
    }
    const q = this.fcSearch.trim().toLowerCase();
    // supplier / category / search narrow everything (cards, charts, table); "Show" picks the rows in the table
    this.fcBase = this.forecast.filter(r => {
      if (this.fcCat && (r.category || 'Other') !== this.fcCat) return false;
      if (this.fcSupplier && (r.supplier || '') !== this.fcSupplier) return false;
      return !q || `${r.item} ${r.code} ${r.item_group} ${r.supplier}`.toLowerCase().includes(q);
    });
    this.fcView = this.fcBase.filter(r => this.fcFilter === 'buy' ? r.buy_qty > 0 : this.fcFilter === 'all' || r.status === this.fcFilter);
    const all = this.fcBase, n = (k: string) => all.filter(r => r.status === k).length, buy = this.fcView.filter(r => r.buy_qty > 0);
    this.fk = { selling: all.filter(r => r.status !== 'nosale').length, out: n('out'), now: n('now'), low: n('low'), over: n('over'),
      buyItems: buy.length, buyQty: this.sum(buy, 'buy_qty'), buyCost: this.sum(buy, 'buy_cost') };
    this.fcTotal = [{ item: '', stock: this.sum(this.fcView, 'stock'), sold: this.sum(this.fcView, 'sold'), buy_qty: this.fk.buyQty, buy_cost: this.fk.buyCost }];
    setTimeout(() => this.drawCharts(), 50);
  }
  fcCount(key: string): number { return this.fcBase.filter(r => r.status === key).length; }
  showFc(key: string) { this.fcFilter = key; this.applyForecast(); this.setView('table'); }

  private drawForecastCharts() {
    this.draw('fcstatus', {
      type: 'bar',
      data: { labels: this.fcStatuses.map(s => s.label), datasets: [{ label: 'Items', data: this.fcStatuses.map(s => this.fcCount(s.key)), backgroundColor: this.fcStatuses.map(s => s.color), borderRadius: 4 }] },
      options: {
        plugins: { legend: { display: false } },
        scales: { y: { beginAtZero: true, title: { display: true, text: 'Items' } }, x: { grid: { display: false } } },
        onClick: (_: any, els: any[]) => { if (els.length) this.showFc(this.fcStatuses[els[0].index].key); },
      },
    });
    // what the suggested order costs per supplier (all items to buy, whatever "Show" is set to)
    const bySupp = new Map<string, { cost: number, items: number }>();
    for (const r of this.fcBase) {
      if (!(r.buy_qty > 0)) continue;
      const k = r.supplier || 'No supplier', s = bySupp.get(k) || { cost: 0, items: 0 };
      s.cost += r.buy_cost; s.items++; bySupp.set(k, s);
    }
    const top = [...bySupp.entries()].sort((a, b) => b[1].cost - a[1].cost).slice(0, 12);
    this.draw('fcsupp', {
      type: 'bar',
      data: { labels: top.map(t => this.cut(t[0], 24)), datasets: [{ label: 'Purchase cost', data: top.map(t => t[1].cost), backgroundColor: GREEN, borderRadius: 4 }] },
      options: {
        indexAxis: 'y',
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)} · ${top[c.dataIndex][1].items} items` } } },
        scales: { x: { beginAtZero: true, ticks: { callback: this.moneyTick } }, y: { grid: { display: false } } },
        onClick: (_: any, els: any[]) => {
          const s = els.length ? top[els[0].index][0] : '';
          if (s && s !== 'No supplier') { this.fcSupplier = s; this.fcFilter = 'buy'; this.applyForecast(); this.setView('table'); }
        },
      },
    });
  }

  billCols: ColDef[] = [
    { headerName: 'Bill', field: 'bill_no', width: 90, cellStyle: { fontWeight: 'bold', color: GREEN, cursor: 'pointer' } },
    { headerName: 'Time', field: 'time', width: 90, valueFormatter: p => this.timeLabel(p.value) },
    { headerName: 'Lines', field: 'lines', width: 75, type: 'rightAligned' },
    { headerName: 'Qty', field: 'qty', width: 75, type: 'rightAligned', valueFormatter: p => this.num(p.value) },
    { headerName: 'Total', field: 'total', width: 105, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Profit', field: 'profit', width: 100, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Paid by', field: 'paid_by', width: 160 },
    { headerName: 'Customer', field: 'customer', flex: 1, minWidth: 120, valueGetter: p => [p.data?.customer, p.data?.mobile].filter(x => x).join(' · ') },
  ];

  constructor(iuserService: IuserService, private router: Router, private route: ActivatedRoute, public qbizo: QbizoService, private host: ElementRef<HTMLElement>, private snack: SnackBarService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  /** Set when the page is opened as one stand-alone report (route data { tab, title }), e.g. qbizo-margins. */
  single: Tab | null = null;
  pageTitle = 'Qbizo Reports';

  async ngOnInit() {
    const d = this.route.snapshot.data || {};
    if (d['tab']) { this.single = d['tab']; this.tab = d['tab']; this.pageTitle = d['title'] || this.pageTitle; }
    if (this.single === 'ageing') {   // stock ageing: the dates pick the stock by the day it came in; opens on all stock
      this.presets = [{ key: 'all', label: 'All stock' }, ...this.presets.filter(p => p.key !== 'today' && p.key !== 'yesterday')];
      this.applyPreset('all', false);
    } else {
      this.applyPreset('today', false);
    }   // open on today's sales; other ranges are one click away
    this.qbizo.onChange(() => this.init());
    this.autoTimer = setInterval(() => this.autoTick(), 60000);
    await this.init();
  }

  ngOnDestroy(): void { clearInterval(this.autoTimer); Object.values(this.charts).forEach(c => c.destroy()); }

  // ───────── auto refresh ─────────
  // While the period reaches today and the tab is visible, read Qbizo again every minute without the loading overlay.
  updatedAt = '';
  private autoTimer: any = null;
  private busy = false;
  get autoOn(): boolean { return !this.single && !!this.to && this.to >= this.iso(new Date()); }
  private autoTick() {
    if (!this.autoOn || this.busy || document.visibilityState !== 'visible' || !this.qbizo.available || !this.qb.configured) return;
    this.load(true);
  }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.qbizo.available && this.qb.configured) this.load();
  }

  // ───────── dates ─────────
  private iso(d: Date): string { return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; }
  applyPreset(key: string, reload = true) {
    this.preset = key;
    const t = new Date(); t.setHours(0, 0, 0, 0);
    const d = (y: number, m: number, day: number) => new Date(y, m, day);
    let f = t, e = t;
    switch (key) {
      case 'today': break;
      case 'all': f = d(2000, 0, 1); break;
      case 'yesterday': f = e = new Date(t.getTime() - 86400000); break;
      case 'week': { const wd = (t.getDay() + 6) % 7; f = new Date(t.getTime() - wd * 86400000); break; }
      case 'month': f = d(t.getFullYear(), t.getMonth(), 1); break;
      case 'lastmonth': f = d(t.getFullYear(), t.getMonth() - 1, 1); e = d(t.getFullYear(), t.getMonth(), 0); break;
      case '30': f = new Date(t.getTime() - 29 * 86400000); break;
      case 'year': f = d(t.getFullYear(), 0, 1); break;
      case 'custom': return;
    }
    this.from = this.iso(f);
    this.to = this.iso(e);
    if (reload) this.load();
  }
  /** Same-length period just before the chosen one (for the ▲▼ on the KPI cards). */
  private prevRange(): { from: string, to: string } {
    const f = new Date(this.from + 'T00:00:00'), t = new Date(this.to + 'T00:00:00');
    const days = Math.round((t.getTime() - f.getTime()) / 86400000) + 1;
    if (this.preset === 'month' || this.preset === 'lastmonth') {
      const pf = new Date(f.getFullYear(), f.getMonth() - 1, 1);
      const pt = new Date(f.getFullYear(), f.getMonth() - 1, Math.min(t.getDate(), new Date(f.getFullYear(), f.getMonth(), 0).getDate()));
      return { from: this.iso(pf), to: this.iso(this.preset === 'lastmonth' ? new Date(f.getFullYear(), f.getMonth(), 0) : pt) };
    }
    return { from: this.iso(new Date(f.getTime() - days * 86400000)), to: this.iso(new Date(f.getTime() - 86400000)) };
  }

  // ───────── loading ─────────
  private fail(r: any) { this.error = r.message || 'Could not load the report'; this.errorCode = r.code || ''; }

  /** silent = the minute auto refresh: no loading overlay. */
  async load(silent = false) {
    if (!this.from || !this.to || this.busy) return;
    this.busy = true;
    try { await this.read(silent); }
    finally { this.busy = false; this.updatedAt = new Date().toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', second: '2-digit' }); }
  }

  private async read(silent: boolean) {
    this.loading = !silent;
    this.error = '';
    const range = { from: this.from, to: this.to };
    if (this.single) {   // stand-alone report page: only its own data
      try { await this.loadTab(); } finally { this.loading = false; }
      return;
    }
    try {
      const [sum, prev, daily, pat, pay, grp] = await Promise.all([
        this.qbizo.report('summary', range), this.qbizo.report('summary', this.prevRange()), this.qbizo.report('daily', range),
        this.qbizo.report('pattern', range), this.qbizo.report('payments', range), this.qbizo.report('groups', range),
      ]);
      const bad = [sum, prev, daily, pat, pay, grp].find(r => !r.ok);
      if (bad) { this.fail(bad); return; }
      this.kpi = sum.sets![0][0];
      this.prev = prev.sets![0][0];
      this.lastBill = this.kpi?.last_bill || '';
      this.daily = this.fillDays(daily.sets![0]);
      this.hours = pat.sets![0];
      this.weekdays = pat.sets![1];
      this.payments = pay.sets![0];
      this.groups = grp.sets![0];
      this.categories = this.byCategory(this.groups);
      this.catTable = this.buildCatTable();
      await this.loadTab();
    } finally {
      this.loading = false;
    }
  }

  /** Data a tab needs beyond the common set (monthly trend, best sellers), then its charts. */
  async loadTab() {
    if (this.tab === 'monthly') {
      const r = await this.qbizo.report('monthly', { to: this.to, months: this.monthsBack });
      if (!r.ok) { this.fail(r); return; }
      this.months = r.sets![0].map((m: any, i: number, a: any[]) => ({
        ...m, growth: i > 0 && a[i - 1].net_sales ? (m.net_sales - a[i - 1].net_sales) * 100 / a[i - 1].net_sales : null,
      }));
    }
    if (this.tab === 'dashboard') { this.loadRecent(); this.loadWeeks(); }   // bills of the chosen period, newest first; weekly comparison
    if (this.tab === 'items' || this.tab === 'dashboard') {
      const r = await this.qbizo.report('topItems', { from: this.from, to: this.to, limit: this.tab === 'items' ? this.itemLimit : 10 });
      if (!r.ok) { this.fail(r); return; }
      this.items = r.sets![0];
    }
    if (this.tab === 'margins') {
      const r = await this.qbizo.report('margins', { from: this.from, to: this.to });
      if (!r.ok) { this.fail(r); return; }
      this.margins = r.sets![0];
      this.marginCats = [...new Set(this.margins.map(m => m.category || 'Other'))].sort();
      this.applyMarginFilter();
    }
    if (this.tab === 'ageing') {
      const r = await this.qbizo.report('ageing', this.ageParams());
      if (!r.ok) { this.fail(r); return; }
      this.ageing = r.sets![0];
      this.ageCats = [...new Set(this.ageing.map(m => m.category || 'Other'))].sort();
      this.applyAgeFilter();
    }
    if (this.tab === 'mix') await this.loadMix();
    if (this.tab === 'suppliers') await this.loadSuppliers();
    if (this.tab === 'offers') await this.loadOffers();
    if (this.tab === 'forecast') {
      const r = await this.qbizo.report('forecast', { days: this.fcDays });
      if (!r.ok) { this.fail(r); return; }
      this.forecast = r.sets![0];
      this.fcCats = [...new Set(this.forecast.map(m => m.category || 'Other'))].sort();
      this.fcSuppliers = [...new Set(this.forecast.map(m => m.supplier).filter((s: any) => s))].sort() as string[];
      this.applyForecast();
    }
    this.computeTotals();
    setTimeout(() => { this.drawCharts(); this.fitGrid(); }, 100);
  }

  setTab(t: Tab) {
    this.tab = t;
    if (this.view === 'summary' && !this.hasSummary()) this.view = 'table';   // that report has no summary cards
    this.loadTab();
  }

  /** Every report (except the dashboard) shows either its table or its graphs; the filters above are shared.
   *  Grids stay alive while hidden (column filters and sorting survive); chart canvases exist only in graph view. */
  view: 'summary' | 'table' | 'graph' = 'table';
  /** Reports with KPI cards get a third "Summary" view for them (and their help note). */
  private static readonly SUMMARY_TABS: Tab[] = ['margins', 'ageing', 'forecast', 'mix', 'offers', 'suppliers'];
  private static readonly DASH_CHARTS = ['daily', 'pay', 'cat', 'hours', 'weekdays', 'weeks'];
  setView(v: 'summary' | 'table' | 'graph') {
    if (this.view === v) return;
    this.view = v;
    if (v === 'graph') { setTimeout(() => this.drawCharts(), 50); return; }
    if (v === 'table') setTimeout(() => this.fitGrid(), 30);
    this.destroyReportCharts();
  }
  private destroyReportCharts() {
    for (const k of Object.keys(this.charts)) {
      if (QbizoReportsComponent.DASH_CHARTS.includes(k)) continue;
      this.charts[k].destroy();
      delete this.charts[k];
    }
  }
  hasSummary(): boolean { return QbizoReportsComponent.SUMMARY_TABS.includes(this.tab); }

  /** Grid height that fills the window below the grid's top edge, so the page itself does not scroll. */
  gridHeight = 560;
  @HostListener('window:resize') fitGrid() {
    const grid = Array.from(this.host.nativeElement.querySelectorAll<HTMLElement>('ag-grid-angular'))
      .find(g => g.offsetParent !== null && !g.closest('.modal'));
    if (!grid) return;
    const top = grid.getBoundingClientRect().top + window.scrollY;
    this.gridHeight = Math.max(360, Math.floor(window.innerHeight - top - 28));
  }

  /** Info popup: how the numbers on the current report are worked out. */
  showInfo() { $('#qbInfoModal').modal('show'); }

  /** Every calendar day in the range, zeros where the shop had no bills (charts need the gaps). */
  private fillDays(rows: any[]): any[] {
    const map = new Map(rows.map(r => [r.day, r]));
    const out: any[] = [];
    const end = new Date(this.to + 'T00:00:00');
    for (let d = new Date(this.from + 'T00:00:00'); d <= end && out.length < 800; d.setDate(d.getDate() + 1)) {
      const k = this.iso(d);
      out.push(map.get(k) || { day: k, weekday: d.toLocaleDateString('en-GB', { weekday: 'long' }), bills: 0, qty: 0, sales: 0, returns: 0, net_sales: 0, profit: 0, cash: 0, bank: 0, discount: 0 });
    }
    return out;
  }

  /** Category table under the donut: the top 8 as in the chart, Others, and the total; margin % = profit / sales.
   *  A plain field set once per load: a getter would give *ngFor new rows on every change detection, and the
   *  re-laid-out table makes the responsive charts resize, which runs change detection again (page freeze). */
  catTable: any[] = [];
  private buildCatTable(): any[] {
    const row = (category: string, list: any[], total = false) => {
      const sales = list.reduce((s, c) => s + c.sales, 0), profit = list.reduce((s, c) => s + c.profit, 0);
      return { category, sales, profit, margin: sales > 0 ? profit * 100 / sales : null, total };
    };
    const top = this.categories.slice(0, 8).map(c => row(c.category, [c]));
    const rest = this.categories.slice(8);
    return [...top, ...(rest.length ? [row(`Others (${rest.length})`, rest)] : []), row('Total', this.categories, true)];
  }

  private byCategory(groups: any[]): any[] {
    const m = new Map<string, any>();
    groups.forEach(g => {
      const c = m.get(g.category) || { category: g.category, sales: 0, profit: 0, qty: 0 };
      c.sales += g.sales || 0; c.profit += g.profit || 0; c.qty += g.qty || 0;
      m.set(g.category, c);
    });
    return [...m.values()].sort((a, b) => b.sales - a.sales);
  }

  // ───────── KPIs ─────────
  get netSales() { return (this.kpi?.sales || 0) - (this.kpi?.returns || 0); }
  get prevNet() { return (this.prev?.sales || 0) - (this.prev?.returns || 0); }
  get other() { return Math.max(0, (this.kpi?.sales || 0) - (this.kpi?.cash || 0) - (this.kpi?.bank || 0)); }
  change(cur: number, prev: number): number | null { return prev ? (cur - prev) * 100 / prev : null; }
  get bestDay() { return this.daily.reduce((b, d) => (!b || d.net_sales > b.net_sales) ? d : b, null as any); }
  get avgPerDay() { return this.kpi?.days_with_sales ? this.netSales / this.kpi.days_with_sales : 0; }
  get peakHour() { const h = this.hours.reduce((b, x) => (!b || x.sales > b.sales) ? x : b, null as any); return h ? this.hourLabel(h.hour) : '—'; }

  // ───────── totals rows ─────────
  totals(rows: any[], fields: string[], extra: any = {}) {
    const t: any = { ...extra };
    fields.forEach(f => t[f] = this.sum(rows, f));
    return [t];
  }
  // Pinned totals are plain fields set once per load (a getter would hand AG-Grid a new array on every change detection).
  dailyTotal: any[] = [];
  monthTotal: any[] = [];
  itemTotal: any[] = [];
  groupTotal: any[] = [];
  groupSales = 0;
  private computeTotals() {
    this.dailyTotal = this.totals(this.daily, ['bills', 'qty', 'sales', 'returns', 'net_sales', 'profit', 'cash', 'bank', 'discount'], { day: '' });
    this.monthTotal = this.totals(this.months, ['days', 'bills', 'qty', 'sales', 'returns', 'net_sales', 'profit'], { month: '', growth: null });
    this.itemTotal = this.totals(this.items, ['qty', 'sales', 'profit'], { item: '' });
    this.groupTotal = this.totals(this.groups, ['qty', 'sales', 'profit'], { category: '' });
    this.groupSales = this.sum(this.groups, 'sales');
  }

  // ───────── recent bills (dashboard): today and yesterday, 10 at a time ─────────
  recent: any[] = [];
  recentCount = 0;
  recentTotal = 0;
  recentGp: number | null = null;

  /** "This month", or "01 Dec – 21 Dec" for a custom range: the period the recent bills are from. */
  get recentPeriod(): string {
    if (this.preset !== 'custom') return this.presets.find(p => p.key === this.preset)?.label || '';
    return this.from === this.to ? this.dayShort(this.from) : `${this.dayShort(this.from)} – ${this.dayShort(this.to)}`;
  }
  recentLoading = false;
  private recentLimit = 10;

  /** This week so far vs the same days last week, day by day, and the last 5 weeks (each vs the week before). */
  async loadWeeks() {
    const today = new Date(); today.setHours(0, 0, 0, 0);
    const mon = new Date(today); mon.setDate(today.getDate() - ((today.getDay() + 6) % 7));
    const add = (d: Date, n: number) => { const x = new Date(d); x.setDate(x.getDate() + n); return x; };
    const start = add(mon, -35);   // 5 earlier weeks, so the oldest shown week has one to compare with
    const r = await this.qbizo.report('daily', { from: this.iso(start), to: this.iso(today) });
    if (!r.ok) { this.weeks = []; this.weekCmp = null; return; }
    const byDay = new Map<string, any>(r.sets![0].map((d: any) => [String(d.day).slice(0, 10), d]));
    const sum = (from: Date, to: Date) => {
      const t = { bills: 0, sales: 0, net_sales: 0, profit: 0 };
      for (let d = new Date(from); d <= to; d = add(d, 1)) {
        const x = byDay.get(this.iso(d));
        if (x) { t.bills += +x.bills || 0; t.sales += +x.sales || 0; t.net_sales += +x.net_sales || 0; t.profit += +x.profit || 0; }
      }
      return t;
    };
    const daysSoFar = Math.round((today.getTime() - mon.getTime()) / 86400000);   // 0 = Monday
    const chg = (a: number, b: number) => b ? (a - b) * 100 / b : null;
    const fmt = (d: Date) => d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short' });
    const weeks = [];
    for (let w = 0; w < 5; w++) {
      const from = add(mon, -7 * w), to = w === 0 ? today : add(from, 6);
      const t = sum(from, to);
      // this week compares with the same days of last week; full weeks with the whole week before
      const p = sum(add(from, -7), add(to, -7));
      weeks.push({
        label: (w === 0 ? 'This week' : w === 1 ? 'Last week' : w + ' weeks ago') + ' · ' + fmt(from) + ' – ' + fmt(to),
        from: this.iso(from), to: this.iso(to), ...t, gp: t.sales ? t.profit * 100 / t.sales : null,
        change: chg(t.net_sales, p.net_sales), current: w === 0,
      });
    }
    this.weeks = weeks;
    const lastSame = sum(add(mon, -7), add(today, -7));
    const val = (d: Date) => +(byDay.get(this.iso(d))?.net_sales || 0);
    this.weekCmp = {
      cur: weeks[0].net_sales, prev: lastSame.net_sales, change: chg(weeks[0].net_sales, lastSame.net_sales), days: daysSoFar + 1,
      curDays: [0, 1, 2, 3, 4, 5, 6].map(i => i <= daysSoFar ? val(add(mon, i)) : null),
      prevDays: [0, 1, 2, 3, 4, 5, 6].map(i => val(add(mon, i - 7))),
    };
    if (this.tab === 'dashboard') setTimeout(() => this.drawWeeks(), 30);
  }
  private drawWeeks() {
    const w = this.weekCmp;
    if (!w) return;
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    this.draw('weeks', {
      type: 'bar',
      data: {
        labels: names,
        datasets: [
          { label: 'Last week', data: w.prevDays, backgroundColor: '#d9c9a3', borderRadius: 4 },
          { label: 'This week', data: w.curDays, backgroundColor: GREEN, borderRadius: 4 },
        ],
      },
      options: {
        plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${c.raw == null ? 'not yet' : this.money(c.raw)}` } } },
        scales: { y: { ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } },
      },
    });
  }

  async loadRecent(more = false) {
    this.recentLimit = more ? Math.min(200, this.recentLimit + 10) : Math.max(10, this.recentLimit);
    this.recentLoading = true;
    try {
      const r = await this.qbizo.report('recentBills', { from: this.from, to: this.to, limit: this.recentLimit });
      if (!r.ok) return;   // the rest of the dashboard still shows; Refresh tries again
      this.recent = r.sets![0];
      this.recentCount = r.sets![1]?.[0]?.bills || 0;
      this.recentTotal = r.sets![1]?.[0]?.total || 0;
      this.recentGp = r.sets![1]?.[0]?.gp_pct ?? null;
    } finally {
      this.recentLoading = false;
    }
  }

  // ── bill items: cost = line total − profit (Qbizo), the bill discount (and round-off) = line totals − bill total,
  //    shared over the lines by line total; GP after discount = bill total − cost ──
  lineCost(x: any): number { return (+x.total || 0) - (+x.profit || 0); }
  lineMargin(x: any): number | null { return +x.total ? (+x.profit || 0) * 100 / +x.total : null; }
  lineGpAfter(x: any): number {
    const t = this.billSum;
    return (+x.profit || 0) - (t && t.sales ? t.billDisc * (+x.total || 0) / t.sales : 0);
  }
  /** GP % of a line after its share of the bill discount: margin after disc. / (line total − share). */
  lineGpPctAfter(x: any): number | null {
    const t = this.billSum;
    const net = (+x.total || 0) - (t && t.sales ? t.billDisc * (+x.total || 0) / t.sales : 0);
    return net ? this.lineGpAfter(x) * 100 / net : null;
  }
  get billSum(): { sales: number; cost: number; gp: number; billDisc: number; gpAfter: number; gpPct: number | null } | null {
    if (!this.bill || !this.billItems.length) return null;
    const sales = this.billItems.reduce((s, x) => s + (+x.total || 0), 0);
    const gp = this.billItems.reduce((s, x) => s + (+x.profit || 0), 0);
    const cost = sales - gp, total = +this.bill.total || 0;
    const billDisc = Math.round((sales - total) * 100) / 100;
    return { sales, cost, gp, billDisc, gpAfter: total - cost, gpPct: total ? (total - cost) * 100 / total : null };
  }

  /** Opens the item in Items & Stock (stock, photos, purchases, suppliers); the totals row has no code. */
  openItem(i: any) { if (i?.code) this.router.navigate(['/qbizo-items'], { queryParams: { q: i.code } }); }
  /** A line in the bill popup: close the popup, then open the item. */
  openBillItem(x: any) {
    if (!x?.code) return;
    $('#qbBillsModal').one('hidden.bs.modal', () => this.openItem(x)).modal('hide');
  }

  /** Opens one recent bill with its items; the back arrow lists that day's bills. */
  async openRecentBill(b: any) {
    this.billDay = b.date;
    this.bills = [];
    this.bill = b;
    this.billItems = [];
    $('#qbBillsModal').modal('show');
    const [items, day] = await Promise.all([this.qbizo.report('billItems', { id: b.id }), this.qbizo.report('bills', { day: b.date })]);
    if (items.ok) this.billItems = items.sets![0]; else this.fail(items);
    if (day.ok) this.bills = day.sets![0];
  }

  // ───────── drill-down ─────────
  async openDay(day: string) {
    if (!day) return;
    this.billDay = day;
    this.bill = null;
    this.billItems = [];
    this.bills = [];
    $('#qbBillsModal').modal('show');
    const r = await this.qbizo.report('bills', { day });
    if (r.ok) this.bills = r.sets![0]; else this.fail(r);
  }
  onDailyRow(e: RowClickedEvent) { if (!e.node.rowPinned) this.openDay(e.data.day); }
  async openBill(e: RowClickedEvent) {
    this.bill = e.data;
    this.billItems = [];
    const r = await this.qbizo.report('billItems', { id: e.data.id });
    if (r.ok) this.billItems = r.sets![0]; else this.fail(r);
  }

  // ───────── charts ─────────
  private draw(key: string, cfg: any) {
    this.charts[key]?.destroy();
    const el = document.getElementById('qb-' + key) as HTMLCanvasElement | null;
    if (!el) return;
    cfg.options = { responsive: true, maintainAspectRatio: false, ...cfg.options };
    this.charts[key] = new Chart(el, cfg);
  }
  private moneyTick = (v: any) => '₹' + this.short(Number(v));

  drawCharts() {
    const days = this.daily.map(d => this.dayShort(d.day));
    if (this.tab === 'dashboard' || this.tab === 'daily') {
      this.draw(this.tab === 'daily' ? 'daily-big' : 'daily', {
        type: 'bar',
        data: {
          labels: days,
          datasets: [
            { type: 'bar', label: 'Net sales', data: this.daily.map(d => d.net_sales), backgroundColor: GREEN, borderRadius: 4, order: 2, yAxisID: 'y' },
            { type: 'line', label: 'Profit', data: this.daily.map(d => d.profit), borderColor: GOLD, backgroundColor: GOLD, tension: .3, pointRadius: 2, order: 1, yAxisID: 'y' },
            { type: 'line', label: 'Bills', data: this.daily.map(d => d.bills), borderColor: TEAL, borderDash: [4, 4], pointRadius: 0, tension: .3, order: 0, yAxisID: 'y2' },
          ],
        },
        options: {
          interaction: { mode: 'index', intersect: false },
          plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => c.dataset.yAxisID === 'y2' ? ` ${c.dataset.label}: ${c.raw}` : ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
          scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, y2: { position: 'right', beginAtZero: true, grid: { display: false }, title: { display: true, text: 'Bills' } }, x: { grid: { display: false } } },
          onClick: (_: any, els: any[]) => { if (els.length) this.openDay(this.daily[els[0].index].day); },
        },
      });
    }
    if (this.tab === 'daily') {
      this.draw('cashbank', {
        type: 'bar',
        data: { labels: days, datasets: [
          { label: 'Cash', data: this.daily.map(d => d.cash), backgroundColor: GREEN, stack: 'p' },
          { label: 'Bank / UPI', data: this.daily.map(d => d.bank), backgroundColor: GOLD, stack: 'p' }] },
        options: { plugins: { legend: { position: 'bottom' } }, scales: { y: { stacked: true, ticks: { callback: this.moneyTick } }, x: { stacked: true, grid: { display: false } } } },
      });
    }
    if (this.tab === 'dashboard') {
      this.draw('pay', {
        type: 'doughnut',
        data: { labels: this.payments.map(p => p.method), datasets: [{ data: this.payments.map(p => p.amount), backgroundColor: PALETTE }] },
        options: { cutout: '62%', plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.label}: ${this.money(c.raw)}` } } } },
      });
      const cats = this.categories.slice(0, 8);
      const rest = this.categories.slice(8).reduce((s, c) => s + c.sales, 0);
      this.draw('cat', {
        type: 'doughnut',
        data: { labels: [...cats.map(c => c.category), ...(rest ? ['Others'] : [])], datasets: [{ data: [...cats.map(c => c.sales), ...(rest ? [rest] : [])], backgroundColor: PALETTE }] },
        options: { cutout: '62%', plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.label}: ${this.money(c.raw)}` } } } },
      });
      const hrs = Array.from({ length: 24 }, (_, h) => this.hours.find(x => x.hour === h) || { hour: h, sales: 0, bills: 0 }).filter(x => x.hour >= 8 && x.hour <= 23 || x.sales > 0);
      this.draw('hours', {
        type: 'bar',
        data: { labels: hrs.map(h => this.hourLabel(h.hour)), datasets: [{ label: 'Sales', data: hrs.map(h => h.sales), backgroundColor: TEAL, borderRadius: 4 }] },
        options: { plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)} · ${hrs[c.dataIndex].bills} bills` } } },
                   scales: { y: { ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } } },
      });
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      const wds = names.map((n, i) => this.weekdays.find(w => w.wd === i) || { wd: i, sales: 0, days: 0, bills: 0 });
      this.draw('weekdays', {
        type: 'bar',
        data: { labels: names, datasets: [{ label: 'Average sales per day', data: wds.map(w => w.days ? w.sales / w.days : 0), backgroundColor: GOLD, borderRadius: 4 }] },
        options: { plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)} per ${names[c.dataIndex]} (${wds[c.dataIndex].days} days)` } } },
                   scales: { y: { ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } } },
      });
      this.drawWeeks();
    }
    if (this.tab === 'monthly') {
      this.draw('months', {
        type: 'bar',
        data: {
          labels: this.months.map(m => this.monthLabel(m.month)),
          datasets: [
            { type: 'bar', label: 'Net sales', data: this.months.map(m => m.net_sales), backgroundColor: GREEN, borderRadius: 6, order: 2, yAxisID: 'y' },
            { type: 'bar', label: 'Profit', data: this.months.map(m => m.profit), backgroundColor: GOLD, borderRadius: 6, order: 3, yAxisID: 'y' },
            { type: 'line', label: 'Bills', data: this.months.map(m => m.bills), borderColor: TEAL, backgroundColor: TEAL, tension: .3, order: 1, yAxisID: 'y2' },
          ],
        },
        options: {
          interaction: { mode: 'index', intersect: false },
          plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => c.dataset.yAxisID === 'y2' ? ` Bills: ${c.raw}` : ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
          scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, y2: { position: 'right', beginAtZero: true, grid: { display: false } }, x: { grid: { display: false } } },
        },
      });
    }
    if (this.tab === 'margins') this.drawMarginCharts();
    if (this.tab === 'ageing') this.drawAgeCharts();
    if (this.tab === 'mix') this.drawMixCharts();
    if (this.tab === 'suppliers') this.drawSupCharts();
    if (this.tab === 'offers') this.drawOfferCharts();
    if (this.tab === 'forecast') this.drawForecastCharts();
    if (this.tab === 'items') {
      const top = this.items.slice(0, 15);
      this.draw('items', {
        type: 'bar',
        data: { labels: top.map(i => this.cut(i.item, 26)), datasets: [
          { label: 'Sales', data: top.map(i => i.sales), backgroundColor: GREEN, borderRadius: 4 },
          { label: 'Profit', data: top.map(i => i.profit), backgroundColor: GOLD, borderRadius: 4 }] },
        options: { indexAxis: 'y', plugins: { legend: { position: 'bottom' }, tooltip: { callbacks: { label: (c: any) => ` ${c.dataset.label}: ${this.money(c.raw)}` } } },
                   scales: { x: { ticks: { callback: this.moneyTick } }, y: { grid: { display: false } } } },
      });
      const g = this.groups.slice(0, 12);
      this.draw('groups', {
        type: 'bar',
        data: { labels: g.map(x => this.cut(x.item_group, 20)), datasets: [{ label: 'Sales', data: g.map(x => x.sales), backgroundColor: PALETTE, borderRadius: 4 }] },
        options: { plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${g[c.dataIndex].category}: ${this.money(c.raw)}` } } },
                   scales: { y: { ticks: { callback: this.moneyTick } }, x: { grid: { display: false } } } },
      });
    }
  }

  /** Margins tab: how many items (in the current filter) fall in each GP % band; click a bar to list them. */
  readonly gpBands = [
    { label: 'Below cost', min: -Infinity, max: 0.0001, color: '#d9534f' }, { label: '0–10%', min: 0.0001, max: 10, color: '#e8806b' },
    { label: '10–20%', min: 10, max: 20, color: '#e0a458' }, { label: '20–30%', min: 20, max: 30, color: '#CFA86E' },
    { label: '30–40%', min: 30, max: 40, color: '#8fb9a8' }, { label: '40–50%', min: 40, max: 50, color: '#669999' },
    { label: '50%+', min: 50, max: Infinity, color: GREEN },
  ];
  /** Clicking a GP band lists its items in the table. */
  private showBand(i: number) {
    this.setView('table');
    setTimeout(() => this.marginGrid?.api?.setFilterModel({ gp_pct: this.bandFilter(this.gpBands[i]) }), 50);
  }
  private drawMarginCharts() {
    const rows = this.marginView.filter(r => r.gp_pct != null);
    const inBand = this.gpBands.map(b => rows.filter(r => r.gp_pct >= b.min && r.gp_pct < b.max));
    const counts = inBand.map(x => x.length);
    const stock = inBand.map(x => this.sum(x, 'stock_cost'));
    const colors = this.gpBands.map(b => b.color), labels = this.gpBands.map(b => b.label);
    const onClick = (_: any, els: any[]) => { if (els.length) this.showBand(els[0].index); };
    this.draw('gpbands', {
      type: 'bar',
      data: { labels, datasets: [{ label: 'Items', data: counts, backgroundColor: colors, borderRadius: 4 }] },
      options: {
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${c.raw} items · stock at cost ${this.money(stock[c.dataIndex])}` } } },
        scales: { y: { beginAtZero: true, title: { display: true, text: 'Items' } }, x: { grid: { display: false }, title: { display: true, text: 'GP % on selling price' } } },
        onClick,
      },
    });
    const totalStock = stock.reduce((a, b) => a + b, 0);
    this.draw('gpstock', {
      type: 'bar',
      data: { labels, datasets: [{ label: 'Stock at cost', data: stock, backgroundColor: colors, borderRadius: 4 }] },
      options: {
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c: any) => ` ${this.money(c.raw)} · ${this.pctOf(c.raw, totalStock)} of stock · ${counts[c.dataIndex]} items` } } },
        scales: { y: { beginAtZero: true, ticks: { callback: this.moneyTick } }, x: { grid: { display: false }, title: { display: true, text: 'GP % on selling price' } } },
        onClick,
      },
    });
  }
  private bandFilter(b: { min: number, max: number }) {
    if (b.min === -Infinity) return { filterType: 'number', type: 'lessThan', filter: 0.0001 };
    if (b.max === Infinity) return { filterType: 'number', type: 'greaterThanOrEqual', filter: b.min };
    return { filterType: 'number', operator: 'AND', conditions: [{ filterType: 'number', type: 'greaterThanOrEqual', filter: b.min }, { filterType: 'number', type: 'lessThan', filter: b.max }] };
  }
  clearGridFilters() { this.marginGrid?.api?.setFilterModel(null); }

  downloadChart(key: string, name: string) {
    const c = this.charts[key];
    if (!c) return;
    const a = document.createElement('a');
    a.href = c.toBase64Image();
    a.download = `${name}-${this.from}-to-${this.to}.png`;
    a.click();
  }

  exportGrid(grid: AgGridAngular | undefined, name: string) {
    grid?.api?.exportDataAsExcel({ fileName: `${name}-${this.from}-to-${this.to}.xlsx` });
  }

  // ───────── formatting ─────────
  sum(rows: any[], f: string): number { return rows.reduce((s, r) => s + (Number(r[f]) || 0), 0); }
  money(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { maximumFractionDigits: 0 }); }
  money2(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: n % 1 ? 2 : 0, maximumFractionDigits: 2 }); }
  pct(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : n.toFixed(1) + '%'; }
  num(v: any): string { const n = Number(v); return v == null || isNaN(n) ? '' : n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  short(n: number): string { const a = Math.abs(n); return a >= 1e7 ? (n / 1e7).toFixed(1) + 'Cr' : a >= 1e5 ? (n / 1e5).toFixed(1) + 'L' : a >= 1e3 ? (n / 1e3).toFixed(a >= 1e4 ? 0 : 1) + 'k' : String(Math.round(n)); }
  pctOf(a: any, b: any): string { const x = Number(a), y = Number(b); return y ? (x * 100 / y).toFixed(1) + '%' : ''; }
  cut(s: string, n: number) { s = s || ''; return s.length > n ? s.slice(0, n - 1) + '…' : s; }
  dayLabel(d: string) { if (!d) return ''; const x = new Date(d + 'T00:00:00'); return x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  dayShort(d: string) { const x = new Date(d + 'T00:00:00'); return x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }); }
  monthLabel(m: string) { if (!m) return ''; const [y, mo] = m.split('-').map(Number); return new Date(y, mo - 1, 1).toLocaleDateString('en-GB', { month: 'short', year: 'numeric' }); }
  hourLabel(h: number) { return h === 0 ? '12 am' : h < 12 ? h + ' am' : h === 12 ? '12 pm' : (h - 12) + ' pm'; }
  /** '14:05' -> '2:05 pm' (Qbizo bill time, shop local time). */
  timeLabel(t: string) { const m = /^(\d{1,2}):(\d{2})/.exec(t || ''); if (!m) return t || ''; const h = +m[1]; return `${h % 12 || 12}:${m[2]} ${h < 12 ? 'am' : 'pm'}`; }
  arrow(v: number | null): string { return v == null ? '' : (v >= 0 ? '▲ ' : '▼ ') + Math.abs(v).toFixed(1) + '%'; }
}
