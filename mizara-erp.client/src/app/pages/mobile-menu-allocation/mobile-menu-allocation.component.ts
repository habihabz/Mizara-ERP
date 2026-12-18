import { Component, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { Role } from '../../models/role.model';
import { IuserService } from '../../services/iuser.service';
import { IroleService } from '../../services/irole.service';
import { IMobileMenuService, MobileRoleMenu } from '../../services/imobile-menu.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IErrorLogService } from '../../services/ierror.log.service';

/**
 * Masters > Mobile Menu Allocation: which staff mobile app screens a role sees, their order and whether each is a
 * tile on the app's home page (otherwise only in the drawer). Admin users always see every screen. The server also
 * refuses app requests to a screen's API when the role lacks it.
 */
@Component({
  selector: 'app-mobile-menu-allocation',
  templateUrl: './mobile-menu-allocation.component.html',
  styleUrls: ['./mobile-menu-allocation.component.css']
})
export class MobileMenuAllocationComponent implements OnInit {
  pageLink = 'mobile-menu-allocation';
  currentUser: User = new User();
  roles: Role[] = [];
  role = 0;
  given: MobileRoleMenu[] = [];   // allocated, in order
  others: MobileRoleMenu[] = [];  // not allocated
  loading = false;
  saving = false;
  dirty = false;

  constructor(iuserService: IuserService, private router: Router, private roleService: IroleService,
    private api: IMobileMenuService, private snack: SnackBarService, private errorLog: IErrorLogService) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) this.router.navigate(['login']);
  }

  ngOnInit(): void {
    this.roleService.getRoles().subscribe(r => {
      this.roles = r;
      if (r.length) { this.role = r[0].r_id; this.load(); }
    }, e => this.log('getRoles', e));
  }

  onRoleChange() {
    if (this.dirty && !confirm('Discard the changes for the previous role?')) return;
    this.load();
  }

  load() {
    if (!this.role) return;
    this.loading = true;
    this.api.getMobileRoleMenus(+this.role).subscribe(list => {
      this.given = list.filter(m => m.allocated_yn === 'Y').sort((a, b) => a.sort - b.sort);
      this.others = list.filter(m => m.allocated_yn !== 'Y');
      this.dirty = false;
      this.loading = false;
    }, e => { this.loading = false; this.log('getMobileRoleMenus', e); this.snack.showError('Could not load the screens'); });
  }

  add(m: MobileRoleMenu) {
    this.others = this.others.filter(x => x !== m);
    m.allocated_yn = 'Y';
    m.home_yn = 'Y';
    this.given.push(m);
    this.dirty = true;
  }

  remove(m: MobileRoleMenu) {
    this.given = this.given.filter(x => x !== m);
    m.allocated_yn = 'N';
    this.others.push(m);
    this.others.sort((a, b) => a.mm_name.localeCompare(b.mm_name));
    this.dirty = true;
  }

  addAll() { [...this.others].forEach(m => this.add(m)); }
  removeAll() { [...this.given].forEach(m => this.remove(m)); }

  move(i: number, step: number) {
    const j = i + step;
    if (j < 0 || j >= this.given.length) return;
    [this.given[i], this.given[j]] = [this.given[j], this.given[i]];
    this.dirty = true;
  }

  toggleHome(m: MobileRoleMenu) {
    m.home_yn = m.home_yn === 'Y' ? 'N' : 'Y';
    this.dirty = true;
  }

  get homeCount(): number { return this.given.filter(m => m.home_yn === 'Y').length; }
  get roleName(): string { return this.roles.find(r => r.r_id == this.role)?.r_name || ''; }

  save() {
    this.saving = true;
    const menus = this.given.map((m, i) => ({ mm_id: m.mm_id, sort: (i + 1) * 10, home_yn: m.home_yn }));
    this.api.saveMobileRoleMenus(+this.role, menus, this.currentUser.u_id).subscribe(r => {
      this.saving = false;
      if (r.id > 0) { this.snack.showSuccess(r.message); this.load(); }
      else this.snack.showError(r.message);
    }, e => { this.saving = false; this.log('saveMobileRoleMenus', e); this.snack.showError(e?.error?.message || 'Could not save'); });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) this.errorLog.createLog(this.pageLink, action, error?.message, this.currentUser.u_id);
  }
}
