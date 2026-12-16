import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent, RowClickedEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { User } from '../../models/user.model';
import { IErrorLogService } from '../../services/ierror.log.service';
import { IShopOrderService } from '../../services/ishop-order.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IuserService } from '../../services/iuser.service';

/** Shop order statuses, in flow order, with the badge colour used everywhere in the ERP. */
export const SHOP_ORDER_STATUS: { [s: string]: { cls: string, icon: string } } = {
  'Pending Payment': { cls: 'st-warn', icon: 'fa-clock-o' },
  'Placed': { cls: 'st-new', icon: 'fa-bell' },
  'Confirmed': { cls: 'st-info', icon: 'fa-check' },
  'Ready to Ship': { cls: 'st-info', icon: 'fa-archive' },
  'Shipped': { cls: 'st-move', icon: 'fa-truck' },
  'Out for Delivery': { cls: 'st-move', icon: 'fa-motorcycle' },
  'Delivered': { cls: 'st-ok', icon: 'fa-check-circle' },
  'Cancelled': { cls: 'st-bad', icon: 'fa-times-circle' },
  'RTO': { cls: 'st-bad', icon: 'fa-undo' },
  'Returned': { cls: 'st-bad', icon: 'fa-reply' },
};

/** Online Shop > Orders: every shop order with its live status; Delhivery shipments are created automatically (or by hand). */
@Component({
  selector: 'app-shop-orders',
  templateUrl: './shop-orders.component.html',
  styleUrls: ['./shop-orders.component.css']
})
export class ShopOrdersComponent implements OnInit, OnDestroy {
  pageLink = 'shop-orders';
  currentUser: User = new User();
  statusInfo = SHOP_ORDER_STATUS;

  tabs = [
    { key: 'Open', label: 'To ship', hint: 'Placed, confirmed, packed' },
    { key: 'Placed', label: 'New' },
    { key: 'Ready to Ship', label: 'Packed' },
    { key: 'In Transit', label: 'In transit' },
    { key: 'Delivered', label: 'Delivered' },
    { key: 'Pending Payment', label: 'Unpaid' },
    { key: 'Returns', label: 'RTO / returned' },
    { key: 'Cancelled', label: 'Cancelled' },
    { key: 'Refund Due', label: 'Refund due' },
    { key: '', label: 'All' },
  ];
  counts: { [k: string]: number } = {};
  filter = { status: 'Open', from_date: '', to_date: '', search: '', payment: '' };
  rows: any[] = [];
  setup: any = null;

  // order view
  view: 'list' | 'order' = 'list';
  o: any = null;
  items: any[] = [];
  events: any[] = [];
  busy = false;
  nextStatus = '';
  statusNote = '';
  note = '';
  notePublic = false;
  pkg = { weight: 0, length: 0, width: 0, height: 0 };
  pickup = { date: '', time: '14:00', count: 1 };
  private timer: any;

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('grid') grid!: AgGridAngular;
  defaultColDef = { sortable: true, filter: true, resizable: true };
  colDefs: ColDef[] = [
    { headerName: 'Order', field: 'so_no', width: 125, pinned: 'left', cellStyle: { fontWeight: 'bold', color: '#07533D', cursor: 'pointer' } },
    { headerName: 'Date', field: 'so_date', width: 135, valueFormatter: p => this.dt(p.value, true) },
    {
      headerName: 'Status', field: 'so_status', width: 150,
      cellRenderer: (p: any) => `<span class="so-st ${this.statusInfo[p.value]?.cls || ''}"><i class="fa ${this.statusInfo[p.value]?.icon || ''}"></i> ${p.value}</span>`
    },
    { headerName: 'Customer', field: 'so_ship_name', width: 160 },
    { headerName: 'Mobile', field: 'so_ship_phone', width: 125 },
    { headerName: 'City', field: 'so_ship_city', width: 120, valueGetter: p => `${p.data.so_ship_city || ''} ${p.data.so_ship_pincode || ''}` },
    { headerName: 'Items', field: 'items', flex: 1, minWidth: 200, tooltipField: 'items' },
    { headerName: 'Total', field: 'so_total', width: 105, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    {
      headerName: 'Payment', field: 'so_payment_mode', width: 140,
      valueGetter: p => `${p.data.so_payment_mode === 'COD' ? 'COD' : 'Online'} · ${p.data.so_payment_status}`,
      cellStyle: p => ({ color: /Refund Due|Pending/.test(p.value || '') ? '#d9534f' : (/Paid|Collected/.test(p.value || '') ? '#07533D' : '#555') })
    },
    {
      headerName: 'Delhivery', field: 'so_awb', width: 220,
      valueGetter: p => p.data.so_awb ? `${p.data.so_awb} · ${p.data.so_courier_status || ''}${p.data.so_courier_location ? ' · ' + p.data.so_courier_location : ''}`
        : (p.data.so_courier_error ? '⚠ ' + p.data.so_courier_error : ''),
      cellStyle: p => (!p.data.so_awb && p.data.so_courier_error ? { color: '#d9534f' } : null) as any,
      tooltipValueGetter: p => p.value
    },
  ];

  constructor(
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private route: ActivatedRoute,
    private snack: SnackBarService,
    private iso: IShopOrderService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  ngOnInit(): void {
    this.pickup.date = this.isoDate(new Date(Date.now() + 86400000));
    this.iso.getSetup().subscribe(s => this.setup = s, e => this.log('getSetup', e));
    const id = Number(this.route.snapshot.queryParamMap.get('id'));
    if (id > 0) this.open(id); else this.load();
    // keep the list fresh: Delhivery updates arrive every few minutes
    this.timer = setInterval(() => { if (this.view === 'list' && document.visibilityState === 'visible') this.load(true); }, 120000);
  }

  ngOnDestroy(): void { clearInterval(this.timer); }

  // ───────── list ─────────
  load(quiet = false) {
    this.iso.getCounts().subscribe(list => {
      const c: any = {};
      list.forEach(x => c[x.status] = x.cnt);
      c['Open'] = (c['Placed'] || 0) + (c['Confirmed'] || 0) + (c['Ready to Ship'] || 0);
      c['In Transit'] = (c['Shipped'] || 0) + (c['Out for Delivery'] || 0);
      c['Returns'] = (c['RTO'] || 0) + (c['Returned'] || 0);
      c[''] = list.filter(x => x.status !== 'Refund Due').reduce((s, x) => s + x.cnt, 0);
      this.counts = c;
    }, e => this.log('getCounts', e));
    const f: any = { ...this.filter, from_date: this.filter.from_date || null, to_date: this.filter.to_date || null };
    this.iso.getShopOrders(f).subscribe(d => this.rows = d, e => { if (!quiet) this.log('getShopOrders', e); });
  }

  setTab(key: string) { this.filter.status = key; this.load(); }

  onGridReady(_: GridReadyEvent) { }

  onRowClicked(e: RowClickedEvent) { if (e.data?.so_id) this.open(e.data.so_id); }

  // ───────── one order ─────────
  open(id: number) {
    this.busy = true;
    this.iso.getShopOrder(id).subscribe(d => {
      this.busy = false;
      this.o = d.order;
      this.items = d.items || [];
      this.events = d.events || [];
      this.view = 'order';
      this.nextStatus = '';
      this.statusNote = '';
      this.note = '';
      this.pkg = { weight: this.o.so_weight_g || 0, length: this.o.so_length_cm || 0, width: this.o.so_width_cm || 0, height: this.o.so_height_cm || 0 };
      this.router.navigate([], { queryParams: { id }, replaceUrl: true });
      window.scrollTo(0, 0);
    }, e => { this.busy = false; this.log('getShopOrder', e); });
  }

  back() {
    this.view = 'list';
    this.o = null;
    this.router.navigate([], { queryParams: {}, replaceUrl: true });
    this.load();
  }

  /** Statuses staff may move this order to by hand (Delhivery moves it automatically once shipped). */
  get nextOptions(): string[] {
    const s = this.o?.so_status;
    const map: { [k: string]: string[] } = {
      'Placed': ['Confirmed', 'Ready to Ship', 'Shipped'],
      'Confirmed': ['Ready to Ship', 'Shipped'],
      'Ready to Ship': ['Shipped', 'Out for Delivery', 'Delivered'],
      'Shipped': ['Out for Delivery', 'Delivered', 'RTO', 'Returned'],
      'Out for Delivery': ['Delivered', 'RTO', 'Returned'],
      'Delivered': ['Returned'],
      'RTO': ['Returned'],
    };
    return map[s] || [];
  }

  get canCancel() { return ['Pending Payment', 'Placed', 'Confirmed', 'Ready to Ship'].includes(this.o?.so_status); }
  get canPush() {
    return !this.o?.so_awb && ['Placed', 'Confirmed'].includes(this.o?.so_status) && (this.o?.so_payment_mode === 'COD' || this.o?.so_payment_status === 'Paid');
  }

  private done(r: { id: number, message: string }, ok: string) {
    this.busy = false;
    if (r.id > 0) { this.snack.showSuccess(ok || r.message); this.open(this.o.so_id); }
    else Swal.fire({ icon: 'warning', title: 'Not done', text: r.message, confirmButtonColor: '#07533D' });
  }
  private failed(action: string, e: any) { this.busy = false; this.log(action, e); this.snack.showError('Something went wrong'); }

  changeStatus() {
    if (!this.nextStatus) return;
    this.busy = true;
    this.iso.updateStatus(this.o.so_id, this.nextStatus, this.statusNote, this.currentUser.u_id)
      .subscribe(r => this.done(r, `Order is now "${this.nextStatus}"`), e => this.failed('updateStatus', e));
  }

  cancelOrder() {
    Swal.fire({
      title: `Cancel order ${this.o.so_no}?`, input: 'text', inputPlaceholder: 'Reason (the customer sees this)',
      text: (this.o.so_awb ? 'The Delhivery shipment is cancelled too. ' : '') + 'Stock goes back to the shelf.' +
        (this.o.so_payment_status === 'Paid' ? ' The online payment will be marked "Refund due".' : ''),
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Cancel order', cancelButtonText: 'Keep it', confirmButtonColor: '#d33',
      inputValidator: v => !v?.trim() ? 'Please give a reason' : null
    }).then(res => {
      if (!res.isConfirmed) return;
      this.busy = true;
      this.iso.cancel(this.o.so_id, res.value.trim(), this.currentUser.u_id).subscribe(r => this.done(r, 'Order cancelled'), e => this.failed('cancel', e));
    });
  }

  addNote() {
    if (!this.note.trim()) return;
    this.busy = true;
    this.iso.addNote(this.o.so_id, this.note.trim(), this.notePublic, this.currentUser.u_id)
      .subscribe(r => this.done(r, this.notePublic ? 'Message shown to the customer' : 'Note saved'), e => this.failed('addNote', e));
  }

  markRefunded() {
    Swal.fire({
      title: 'Mark as refunded?', input: 'text', inputPlaceholder: 'Razorpay refund id or note (optional)',
      text: 'Do the refund in the Razorpay dashboard first.', showCancelButton: true, confirmButtonText: 'Mark refunded', confirmButtonColor: '#07533D'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.busy = true;
      this.iso.markRefunded(this.o.so_id, res.value || '', this.currentUser.u_id).subscribe(r => this.done(r, 'Refund recorded'), e => this.failed('markRefunded', e));
    });
  }

  savePackage() {
    this.busy = true;
    this.iso.updatePackage({ id: this.o.so_id, weight: Number(this.pkg.weight), length: Number(this.pkg.length) || undefined,
      width: Number(this.pkg.width) || undefined, height: Number(this.pkg.height) || undefined, user: this.currentUser.u_id })
      .subscribe(r => this.done(r, 'Parcel size saved'), e => this.failed('updatePackage', e));
  }

  sendToDelhivery() {
    this.busy = true;
    this.iso.sendToDelhivery(this.o.so_id, this.currentUser.u_id).subscribe(r => this.done(r, r.message), e => this.failed('sendToDelhivery', e));
  }

  refreshTracking() {
    this.busy = true;
    this.iso.refreshTracking(this.o.so_id).subscribe(r => this.done(r, r.message), e => this.failed('refreshTracking', e));
  }

  cancelShipment() {
    Swal.fire({ title: 'Cancel the Delhivery shipment?', text: `AWB ${this.o.so_awb} is cancelled at Delhivery. The order stays open so you can ship it again.`,
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Cancel shipment', confirmButtonColor: '#d33' }).then(res => {
      if (!res.isConfirmed) return;
      this.busy = true;
      this.iso.cancelShipment(this.o.so_id, this.currentUser.u_id).subscribe(r => this.done(r, 'Shipment cancelled'), e => this.failed('cancelShipment', e));
    });
  }

  printLabel() {
    const w = window.open('', '_blank');
    this.iso.label(this.o.so_id).subscribe(r => {
      if (r.id > 0 && /^https:\/\//.test(r.message)) { if (w) w.location.href = r.message; else window.open(r.message, '_blank'); }
      else { w?.close(); Swal.fire({ icon: 'info', title: 'No label yet', text: r.message, confirmButtonColor: '#07533D' }); }
    }, e => { w?.close(); this.failed('label', e); });
  }

  requestPickup() {
    this.busy = true;
    this.iso.requestPickup(this.pickup.date, this.pickup.time, this.pickup.count).subscribe(r => {
      this.busy = false;
      Swal.fire({ icon: r.id > 0 ? 'success' : 'warning', title: r.id > 0 ? 'Pickup booked' : 'Not booked', text: r.message, confirmButtonColor: '#07533D' });
    }, e => this.failed('requestPickup', e));
  }

  printSlip() { window.print(); }

  whatsApp(): string {
    const d = String(this.o?.so_ship_phone || '').replace(/\D/g, '').slice(-10);
    const text = `Hi ${this.o?.so_ship_name}, this is Mizara Fancy Store about your order ${this.o?.so_no}.`;
    return d.length === 10 ? `https://wa.me/91${d}?text=${encodeURIComponent(text)}` : '';
  }

  // ───────── helpers ─────────
  money(v: any): string { const n = Number(v); return v == null || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { maximumFractionDigits: 2 }); }
  dt(v: any, time = false): string {
    if (!v) return '';
    const d = new Date(v);
    if (isNaN(d.getTime())) return '';
    return d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: '2-digit' }) + (time ? ' ' + d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }) : '');
  }
  stInfo(s: string) { return this.statusInfo[s] || { cls: '', icon: '' }; }
  isoDate(d: Date): string { return d.toISOString().slice(0, 10); }
  delhiveryLink(awb: string) { return `https://www.delhivery.com/track/package/${encodeURIComponent(awb)}`; }
  imageUrl(f: string) { return f ? `/api/Public/image/${encodeURIComponent(f)}` : ''; }

  private log(action: string, error: any) {
    if (error?.status !== 401) this.ierrorLog.createLog(this.pageLink, action, error?.message, this.currentUser.u_id);
  }
}
