import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { CellClickedEvent, ColDef } from 'ag-grid-community';
import { firstValueFrom } from 'rxjs';
import Swal from 'sweetalert2';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { IConstantService } from '../../services/iconstant.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';
import { WhatsAppInvite, WhatsAppInviteService } from '../../services/whatsapp-invite.service';

const GREEN = '#07533D', TEAL = '#669999';
const WA_GREEN = '#25D366';

/**
 * Offline ERP > Qbizo Customers: customers saved in Qbizo (name, phone, bills, spent, last visit) and their
 * WhatsApp community invite status. WhatsApp cannot add people to a Community by API, so "Invite" opens
 * WhatsApp (wa.me) with the invite message ready; the ERP records the invite so nobody is messaged twice.
 * Settings: Constants WHATSAPP_COMMUNITY_LINK and WHATSAPP_INVITE_MESSAGE ({name}, {link}).
 */
@Component({
  selector: 'app-qbizo-customers',
  templateUrl: './qbizo-customers.component.html',
  styleUrls: ['./qbizo-customers.component.css']
})
export class QbizoCustomersComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  loading = false;
  error = '';

  customers: any[] = [];
  view: any[] = [];
  invites = new Map<string, WhatsAppInvite>();
  communityLink = '';
  inviteMessage = 'Hi {name}, thank you for shopping at Mizara Fancy! Join our WhatsApp community for new arrivals and offers: {link}';

  search = '';
  status = 'all';          // all | none | Invited | Joined | Declined | nophone
  k = { total: 0, phone: 0, invited: 0, joined: 0, pending: 0 };

  @ViewChild('grid') grid?: AgGridAngular;
  defaultColDef: ColDef = { sortable: true, filter: true, resizable: true };
  cols: ColDef[] = [
    { headerName: 'Customer', field: 'name', pinned: 'left', minWidth: 180, flex: 1, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Phone', field: 'phone', width: 125 },
    {
      headerName: 'WhatsApp', colId: 'actions', width: 260, sortable: false, filter: false, pinned: 'right',
      cellRenderer: (p: any) => this.actionsHtml(p.data),
    },
    {
      headerName: 'Community', field: 'wa_status', width: 125,
      cellRenderer: (p: any) => p.value ? `<span class="wa-badge wa-${String(p.value).toLowerCase()}">${p.value}</span>` : (p.data?.wa ? '<span class="wa-badge wa-none">Not invited</span>' : '<span class="text-muted">No phone</span>'),
    },
    { headerName: 'Invites', field: 'wa_count', width: 85, type: 'rightAligned', valueFormatter: p => p.value || '' },
    { headerName: 'Last invited', field: 'wa_last', width: 135, valueFormatter: p => this.dateTime(p.value) },
    { headerName: 'Bills', field: 'bills', width: 80, type: 'rightAligned' },
    { headerName: 'Spent', field: 'spent', width: 105, type: 'rightAligned', valueFormatter: p => this.money(p.value) },
    { headerName: 'Last visit', field: 'last_visit', width: 115, valueFormatter: p => this.date(p.value), sort: 'desc' },
    { headerName: 'First visit', field: 'first_visit', width: 115, valueFormatter: p => this.date(p.value) },
    { headerName: 'Address', field: 'address', width: 150 },
    { headerName: 'Code', field: 'code', width: 90 },
  ];

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService,
              private inviteService: WhatsAppInviteService, private constants: IConstantService, private snack: SnackBarService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.qbizo.onChange(() => this.init());
    await this.init();
  }

  private async init() {
    this.qb = await this.qbizo.status();
    if (this.qbizo.available && this.qb.configured) this.load();
  }

  async load() {
    this.loading = true;
    this.error = '';
    try {
      const [r, inv, link, msg] = await Promise.all([
        this.qbizo.report('customers', {}),
        firstValueFrom(this.inviteService.getWhatsAppInvites()).catch(() => [] as WhatsAppInvite[]),
        firstValueFrom(this.constants.getConstantByKey('WHATSAPP_COMMUNITY_LINK')).catch(() => null),
        firstValueFrom(this.constants.getConstantByKey('WHATSAPP_INVITE_MESSAGE')).catch(() => null),
      ]);
      if (!r.ok) { this.error = r.message || 'Could not load customers'; return; }
      this.communityLink = (link?.cn_value || '').trim();
      if (msg?.cn_value?.trim()) this.inviteMessage = msg.cn_value.trim();
      this.invites = new Map(inv.map(i => [i.wi_phone, i]));
      this.customers = r.sets![0].map((c: any) => ({ ...c, wa: WhatsAppInviteService.toWhatsApp(c.phone) }));
      this.mergeInvites();
    } finally {
      this.loading = false;
    }
  }

  /** Copies the invite status onto each customer row, then filters. */
  private mergeInvites() {
    this.customers.forEach(c => {
      const i = c.wa ? this.invites.get(c.wa) : undefined;
      c.wa_status = i?.wi_status || null;
      c.wa_count = i?.wi_invite_count || 0;
      c.wa_last = i?.wi_last_invited || null;
    });
    this.applyFilter();
  }

  applyFilter() {
    const q = this.search.trim().toLowerCase();
    this.view = this.customers.filter(c => {
      if (q && !`${c.name} ${c.phone} ${c.address || ''} ${c.code || ''}`.toLowerCase().includes(q)) return false;
      switch (this.status) {
        case 'none': return !!c.wa && !c.wa_status;
        case 'nophone': return !c.wa;
        case 'all': return true;
        default: return c.wa_status === this.status;
      }
    });
    const all = this.customers;
    this.k = {
      total: all.length,
      phone: all.filter(c => c.wa).length,
      invited: all.filter(c => c.wa_status === 'Invited').length,
      joined: all.filter(c => c.wa_status === 'Joined').length,
      pending: all.filter(c => c.wa && !c.wa_status).length,
    };
  }

  // ───────── actions ─────────
  private actionsHtml(c: any): string {
    if (!c?.wa) return '<span class="text-muted">—</span>';
    const invited = !!c.wa_status;
    return `<div class="wa-actions">
      <button type="button" class="wa-btn wa-send" data-act="invite" title="Open WhatsApp with the invite message">
        <i class="fa fa-whatsapp"></i> ${invited ? 'Invite again' : 'Invite'}</button>
      ${c.wa_status !== 'Joined' ? '<button type="button" class="wa-btn" data-act="joined" title="Mark as joined the community"><i class="fa fa-check"></i> Joined</button>' : ''}
      ${invited ? '<button type="button" class="wa-btn wa-undo" data-act="undo" title="Forget this invite"><i class="fa fa-undo"></i></button>' : ''}
    </div>`;
  }

  onCellClicked(e: CellClickedEvent) {
    const act = (e.event?.target as HTMLElement | null)?.closest('[data-act]')?.getAttribute('data-act');
    if (!act || !e.data) return;
    if (act === 'invite') this.invite(e.data);
    if (act === 'joined') this.setStatus(e.data, 'Joined');
    if (act === 'undo') this.undo(e.data);
  }

  private message(c: any): string {
    const first = String(c.name || '').trim().split(/\s+/)[0] || '';
    const name = first ? first.charAt(0).toUpperCase() + first.slice(1).toLowerCase() : 'there';
    return this.inviteMessage.replace(/\{name\}/g, name).replace(/\{link\}/g, this.communityLink);
  }

  async invite(c: any) {
    if (!this.communityLink) {
      Swal.fire({ icon: 'info', title: 'Community link not set', confirmButtonColor: GREEN,
        html: 'Add the WhatsApp community invite link first:<br><b>Config &gt; Constants &gt; WHATSAPP_COMMUNITY_LINK</b><br><small>(WhatsApp &gt; your Community &gt; Invite members &gt; Copy link)</small>' });
      return;
    }
    window.open(`https://wa.me/${c.wa}?text=${encodeURIComponent(this.message(c))}`, '_blank', 'noopener');
    await this.save(c, 'Invited', `Invite to ${c.name} recorded — press Send in WhatsApp`);
  }

  async setStatus(c: any, status: 'Joined' | 'Declined') { await this.save(c, status, `${c.name} marked as ${status.toLowerCase()}`); }

  private async save(c: any, status: string, ok: string) {
    try {
      const r = await firstValueFrom(this.inviteService.createOrUpdateWhatsAppInvite(c.wa, c.name, status, this.currentUser.u_id));
      if (!r?.id) { this.snack.showError(r?.message || 'Could not save'); return; }
      const old = this.invites.get(c.wa);
      this.invites.set(c.wa, {
        wi_id: r.id, wi_phone: c.wa, wi_name: c.name, wi_status: status,
        wi_invite_count: (old?.wi_invite_count || 0) + (status === 'Invited' ? 1 : 0),
        wi_last_invited: status === 'Invited' ? new Date().toISOString() : old?.wi_last_invited,
      });
      this.mergeInvites();
      this.snack.showSuccess(ok);
    } catch (e: any) {
      this.snack.showError(e?.error?.message || 'Could not save');
    }
  }

  async undo(c: any) {
    const res = await Swal.fire({ icon: 'question', title: `Forget the invite to ${c.name}?`, text: 'Use this if it went to the wrong number or was not sent.',
      showCancelButton: true, confirmButtonText: 'Forget invite', confirmButtonColor: GREEN });
    if (!res.isConfirmed) return;
    try {
      const r = await firstValueFrom(this.inviteService.deleteWhatsAppInvite(c.wa));
      if (!r?.id) { this.snack.showError(r?.message || 'Could not remove'); return; }
      this.invites.delete(c.wa);
      this.mergeInvites();
      this.snack.showSuccess('Invite removed');
    } catch (e: any) {
      this.snack.showError(e?.error?.message || 'Could not remove');
    }
  }

  /** Copies the shown customers' numbers (+91…, one per line), e.g. to add them to WhatsApp in one go. */
  async copyNumbers() {
    const nums = this.view.filter(c => c.wa).map(c => '+' + c.wa);
    if (!nums.length) { this.snack.showWarning('No phone numbers in this list'); return; }
    try { await navigator.clipboard.writeText(nums.join('\n')); this.snack.showSuccess(`${nums.length} numbers copied`); }
    catch { this.snack.showError('Copy failed — use Excel instead'); }
  }

  exportExcel() {
    this.grid?.api?.exportDataAsExcel({ fileName: `qbizo-customers-${new Date().toISOString().slice(0, 10)}.xlsx`,
      columnKeys: ['name', 'phone', 'wa_status', 'wa_count', 'wa_last', 'bills', 'spent', 'last_visit', 'first_visit', 'address', 'code'] });
  }

  // ───────── formatting ─────────
  money(v: any): string { const n = Number(v); return v == null || v === '' || isNaN(n) ? '' : '₹' + n.toLocaleString('en-IN', { maximumFractionDigits: 0 }); }
  date(d: string) { if (!d) return ''; const x = new Date(d + 'T00:00:00'); return x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }); }
  dateTime(d: string) { if (!d) return ''; const x = new Date(d); return isNaN(x.getTime()) ? '' : x.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }) + ' ' + x.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); }
  readonly teal = TEAL;
  readonly waGreen = WA_GREEN;
}
