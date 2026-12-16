import { Component, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { QbizoService, QbizoStatus } from '../../services/qbizo.service';

/**
 * Desktop app start screen (shown after login on the desktop): choose Online ERP, Offline ERP (Qbizo reports),
 * the website or the online shop. Web users go straight to the dashboard.
 */
@Component({
  selector: 'app-start',
  templateUrl: './start.component.html',
  styleUrls: ['./start.component.css']
})
export class StartComponent implements OnInit {
  currentUser: User = new User();
  qb: QbizoStatus = { configured: false };
  hour = new Date().getHours();

  constructor(iuserService: IuserService, private router: Router, public qbizo: QbizoService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  async ngOnInit() {
    this.qb = await this.qbizo.status();
    this.qbizo.onChange(async () => this.qb = await this.qbizo.status());
  }

  get greeting(): string { return this.hour < 12 ? 'Good morning' : this.hour < 17 ? 'Good afternoon' : 'Good evening'; }

  online() { this.router.navigate(['dashboard']); }
  offline() { if (this.qb.configured) this.router.navigate(['qbizo-reports']); else this.qbizo.openSettings(); }
  /** Other sites open in the normal browser (the desktop app keeps its window on the ERP). */
  open(url: string) { window.open(url, '_blank', 'noopener'); }
}
