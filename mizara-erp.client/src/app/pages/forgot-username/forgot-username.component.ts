import { Component, HostListener, ElementRef } from '@angular/core';
import { ILoginService } from '../../services/ilogin.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { PasswordResetParms } from '../../models/password.reset';
import { DbResult } from '../../models/dbresult.model';

@Component({
  selector: 'app-forgot-username',
  templateUrl: './forgot-username.component.html',
  styleUrls: ['../login/login.component.css', '../forgot-password/forgot-password.component.css']
})
export class ForgotUsernameComponent {
  pageLink: string = 'forgot-username';
  step: string = 'email';
  passwordResetParms: PasswordResetParms = new PasswordResetParms();
  isSubmitting: boolean = false;

  constructor(private iloginService: ILoginService, private snackBarService: SnackBarService,
    private ierrorLog: IErrorLogService, private el: ElementRef) { }

  @HostListener('document:mousemove', ['$event'])
  onMouseMove(event: MouseEvent) {
    const x = (event.clientX / window.innerWidth - 0.5);
    const y = (event.clientY / window.innerHeight - 0.5);
    const container = this.el.nativeElement.querySelector('.login-page-container') as HTMLElement;
    if (container) {
      container.style.setProperty('--mouse-x', x.toString());
      container.style.setProperty('--mouse-y', y.toString());
    }
  }

  sendUsernameReminder(): void {
    const email = this.passwordResetParms.email.trim();
    if (!email) {
      this.snackBarService.showWarning('Enter your email');
      return;
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      this.snackBarService.showWarning('Enter a valid email');
      return;
    }
    this.isSubmitting = true;
    this.iloginService.sendUsernameReminder(this.passwordResetParms).subscribe({
      next: (data: DbResult) => {
        this.isSubmitting = false;
        if (data.message === 'Success') {
          this.step = 'sent';
        } else if (data.message === 'No Account') {
          this.step = 'noAccount';
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      error: (error: any) => {
        this.isSubmitting = false;
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'sendUsernameReminder', error.message, 0);
        }
        this.snackBarService.showError('Something went wrong. Please try again');
      }
    });
  }

  goBack(): void {
    this.step = 'email';
  }
}