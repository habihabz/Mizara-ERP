import { Component, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { ColDef, DomLayoutType } from 'ag-grid-community';
import { format, subDays } from 'date-fns';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { DateRange } from '../../directives/date-range.directive';
import { User } from '../../models/user.model';
import { WebEnquiry } from '../../models/website.model';
import { IuserService } from '../../services/iuser.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IWebsiteService } from '../../services/iwebsite.service';
declare var $: any;

/** Website > Website Enquiries: messages sent from the website's Contact Us form. */
@Component({
  selector: 'app-website-enquiries',
  templateUrl: './website-enquiries.component.html',
  styleUrls: ['./website-enquiries.component.css']
})
export class WebsiteEnquiriesComponent implements OnInit {
  pageLink = 'website-enquiries';
  currentUser: User = new User();

  enquiries: WebEnquiry[] = [];
  status = '';
  from_date = format(subDays(new Date(), 90), 'yyyy-MM-dd');
  to_date = format(new Date(), 'yyyy-MM-dd');

  selected: WebEnquiry | null = null;
  editStatus = 'New';
  editNotes = '';

  domLayout: DomLayoutType = 'autoHeight';
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true, resizable: true };

  colDefs: ColDef[] = [
    { headerName: 'Received', field: 'we_cre_date', width: 150, valueFormatter: p => this.fmt(p.value) },
    {
      headerName: 'Status', field: 'we_status', width: 100,
      cellRenderer: (p: any) => `<span class="badge ${p.value === 'New' ? 'badge-warning' : p.value === 'Replied' ? 'badge-info' : 'badge-secondary'}">${p.value}</span>`
    },
    { headerName: 'Name', field: 'we_name', width: 160, cellStyle: { fontWeight: 'bold' } },
    { headerName: 'Phone', field: 'we_phone', width: 140 },
    { headerName: 'Email', field: 'we_email', width: 180 },
    { headerName: 'Subject', field: 'we_subject', width: 160 },
    { headerName: 'Message', field: 'we_message', flex: 1, minWidth: 220 },
    {
      headerName: 'Open', width: 95, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Open', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-envelope-open', onEdit: (d: any) => this.open(d) }
    },
    {
      headerName: 'Delete', width: 90, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: '', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: (d: any) => this.remove(d) }
    },
  ];

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private iweb: IWebsiteService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.load();
  }

  get newCount(): number {
    return this.enquiries.filter(e => e.we_status === 'New').length;
  }

  load() {
    this.iweb.getEnquiries(this.status, this.from_date, this.to_date).subscribe(
      d => this.enquiries = d,
      e => this.log('getWebEnquiries', e)
    );
  }

  onRangeChange(range: DateRange) {
    this.from_date = range.from;
    this.to_date = range.to;
    this.load();
  }

  open(e: WebEnquiry) {
    this.selected = e;
    this.editStatus = e.we_status === 'New' ? 'Replied' : e.we_status;
    this.editNotes = e.we_notes || '';
    $('#enquiryModal').modal('show');
  }

  waLink(phone: string | null): string {
    const digits = (phone || '').replace(/\D/g, '');
    return digits ? `https://wa.me/${digits}` : '';
  }

  save() {
    if (!this.selected) return;
    this.iweb.updateEnquiry(this.selected.we_id, this.editStatus, this.editNotes, this.currentUser.u_id).subscribe(
      r => {
        if (r.id > 0) {
          this.snackBarService.showSuccess('Saved');
          $('#enquiryModal').modal('hide');
          this.load();
        } else {
          this.snackBarService.showError(r.message);
        }
      },
      e => this.log('updateWebEnquiry', e)
    );
  }

  remove(e: WebEnquiry) {
    Swal.fire({
      title: 'Delete this message?', text: `From ${e.we_name}. This cannot be undone – mark it Closed to keep it.`,
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.iweb.deleteEnquiry(e.we_id).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); this.load(); } else { this.snackBarService.showError(r.message); } },
        err => this.log('deleteWebEnquiry', err)
      );
    });
  }

  fmt(v: string | null): string {
    return v ? format(new Date(v), 'dd-MMM-yyyy hh:mm a') : '';
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
