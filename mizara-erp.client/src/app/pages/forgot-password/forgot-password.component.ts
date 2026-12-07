import { Component, OnDestroy, HostListener, ElementRef } from '@angular/core';
import { Router } from '@angular/router';
import { ILoginService } from '../../services/ilogin.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { PasswordResetParms, PasswordResetResult } from '../../models/password.reset';
import { DbResult } from '../../models/dbresult.model';

@Component({
  selector: 'app-forgot-password',
  templateUrl: './forgot-password.component.html',
  styleUrls: ['../login/login.component.css', './forgot-password.component.css']
})
export class ForgotPasswordComponent implements OnDestroy {
  pageLink: string = 'forgot-password';
  step: string = 'username';
  passwordResetParms: PasswordResetParms = new PasswordResetParms();
  confirmPassword: string = '';
  maskedEmail: string = '';
  isSubmitting: boolean = false;
  resendSeconds: number = 0;
  private resendTimer: any;

  constructor(private router: Router, private iloginService: ILoginService,
    private snackBarService: SnackBarService, private ierrorLog: IErrorLogService,
    private el: ElementRef) { }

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

  sendPasswordResetCode(): void {
    if (!this.passwordResetParms.username.trim()) {
      this.snackBarService.showWarning('Enter your username');
      return;
    }
    this.isSubmitting = true;
    this.iloginService.sendPasswordResetCode(this.passwordResetParms).subscribe({
      next: (data: PasswordResetResult) => {
        this.isSubmitting = false;
        if (data.message === 'Success') {
          this.maskedEmail = data.email;
          this.passwordResetParms.code = '';
          this.step = 'code';
          this.startResendTimer();
          this.snackBarService.showSuccess('Code sent to your email');
        } else if (data.message === 'No Email') {
          this.step = 'noEmail';
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      error: (error: any) => {
        this.isSubmitting = false;
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'sendPasswordResetCode', error.message, 0);
        }
        this.snackBarService.showError('Something went wrong. Please try again');
      }
    });
  }

  verifyPasswordResetCode(): void {
    if (this.passwordResetParms.code.trim().length !== 6) {
      this.snackBarService.showWarning('Enter the 6-digit code');
      return;
    }
    this.isSubmitting = true;
    this.iloginService.verifyPasswordResetCode(this.passwordResetParms).subscribe({
      next: (data: DbResult) => {
        this.isSubmitting = false;
        if (data.message === 'Success') {
          this.passwordResetParms.password = '';
          this.confirmPassword = '';
          this.step = 'password';
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      error: (error: any) => {
        this.isSubmitting = false;
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'verifyPasswordResetCode', error.message, 0);
        }
        this.snackBarService.showError('Something went wrong. Please try again');
      }
    });
  }

  resetPassword(): void {
    if (!this.passwordResetParms.password) {
      this.snackBarService.showWarning('Enter a new password');
      return;
    }
    if (this.passwordResetParms.password !== this.confirmPassword) {
      this.snackBarService.showWarning('Passwords do not match');
      return;
    }
    this.isSubmitting = true;
    this.iloginService.resetPassword(this.passwordResetParms).subscribe({
      next: (data: DbResult) => {
        this.isSubmitting = false;
        if (data.message === 'Success') {
          this.snackBarService.showSuccess('Password changed. Please log in');
          this.router.navigate(['login']);
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      error: (error: any) => {
        this.isSubmitting = false;
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'resetPassword', error.message, 0);
        }
        this.snackBarService.showError('Something went wrong. Please try again');
      }
    });
  }

  resendCode(): void {
    if (this.resendSeconds > 0 || this.isSubmitting) {
      return;
    }
    this.sendPasswordResetCode();
  }

  goBack(): void {
    this.step = 'username';
  }

  enterCode(): void {
    if (!this.passwordResetParms.username.trim()) {
      this.snackBarService.showWarning('Enter your username');
      return;
    }
    this.step = 'code';
  }

  private startResendTimer(): void {
    this.clearResendTimer();
    this.resendSeconds = 60;
    this.resendTimer = setInterval(() => {
      this.resendSeconds--;
      if (this.resendSeconds <= 0) {
        this.clearResendTimer();
      }
    }, 1000);
  }

  private clearResendTimer(): void {
    if (this.resendTimer) {
      clearInterval(this.resendTimer);
      this.resendTimer = null;
    }
    this.resendSeconds = 0;
  }

  ngOnDestroy(): void {
    this.clearResendTimer();
  }
}