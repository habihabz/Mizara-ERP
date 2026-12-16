import { Component, OnDestroy, OnInit } from '@angular/core';
import { Subscription } from 'rxjs';
import { Router } from '@angular/router';
import { format } from 'date-fns';
import { IuserService } from '../../services/iuser.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { AppConstant } from '../../models/constant.model';
import { IConstantService } from '../../services/iconstant.service';

@Component({
  selector: 'app-constants',
  templateUrl: './constants.component.html',
  styleUrl: './constants.component.css'
})
export class ConstantsComponent implements OnInit, OnDestroy {
  pageLink: string = 'constants';
  constants: AppConstant[] = [];
  originalValues: { [id: number]: string } = {};
  savingId: number | null = null;
  currentUser: User = new User();
  search = '';

  /** Constants matching the search box (key, name, value or description). Same objects, so edits still save. */
  get shown(): AppConstant[] {
    const words = this.search.trim().toLowerCase().split(/\s+/).filter(w => w);
    if (!words.length) return this.constants;
    return this.constants.filter(c => {
      const text = `${c.cn_key} ${c.cn_name} ${c.cn_value ?? ''} ${c.cn_description ?? ''}`.toLowerCase();
      return words.every(w => text.includes(w));
    });
  }
  trackById = (_: number, c: AppConstant) => c.cn_id;
  private subscription: Subscription = new Subscription();

  constructor(
    private iuserService: IuserService,
    private router: Router,
    private ierrorLog: IErrorLogService,
    private iconstantService: IConstantService,
    private snackBarService: SnackBarService
  ) {
    this.currentUser = this.iuserService.getCurrentUser();
    if (this.currentUser.u_id === 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.getConstants();
    this.subscription.add(
      this.iconstantService.refreshConstants$.subscribe(() => {
        this.getConstants();
      })
    );
  }

  ngOnDestroy(): void {
    this.subscription.unsubscribe();
  }

  getConstants(): void {
    this.iconstantService.getConstants().subscribe({
      next: (data: AppConstant[]) => {
        this.constants = data || [];
        this.originalValues = {};
        this.constants.forEach(c => {
          this.originalValues[c.cn_id] = c.cn_value ?? '';
        });
      },
      error: (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getConstants', error.message, this.currentUser.u_id);
        }
      }
    });
  }

  isChanged(item: AppConstant): boolean {
    return (item.cn_value ?? '') !== (this.originalValues[item.cn_id] ?? '');
  }

  formatDateTime(val?: string): string {
    return val ? format(new Date(val), 'yyyy-MM-dd hh:mm:ss a') : '';
  }

  onValueChange(item: AppConstant): void {
    if (!this.isChanged(item)) {
      return;
    }

    if (item.cn_value_type === 'Date' && !item.cn_value) {
      item.cn_value = this.originalValues[item.cn_id] ?? '';
      return;
    }

    this.saveValue(item);
  }

  saveValue(item: AppConstant): void {
    const payload: AppConstant = {
      ...item,
      cn_upd_by: this.currentUser.u_id
    };

    this.savingId = item.cn_id;
    this.iconstantService.updateConstantValue(payload).subscribe({
      next: (res: DbResult) => {
        this.savingId = null;
        if (res.message === 'Success') {
          this.originalValues[item.cn_id] = item.cn_value ?? '';
          this.iconstantService.refreshConstants();
          this.snackBarService.showSuccess('Value Updated Successfully');
        } else {
          item.cn_value = this.originalValues[item.cn_id] ?? '';
          this.snackBarService.showError(res.message);
        }
      },
      error: (error: any) => {
        this.savingId = null;
        item.cn_value = this.originalValues[item.cn_id] ?? '';
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'updateConstantValue', error.message, this.currentUser.u_id);
        }
      }
    });
  }
}
