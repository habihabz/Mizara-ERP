import { Component, OnInit, HostListener, ElementRef } from '@angular/core';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { ILoginService } from '../../services/ilogin.service';
import { UserCredential } from '../../models/usercredential.model';
import { SnackBarService } from '../../services/isnackbar.service';

@Component({
  selector: 'app-login',
  templateUrl: './login.component.html',
  styleUrls: ['./login.component.css']
})
export class LoginComponent implements OnInit {
  user: User = new User();
  credential: UserCredential = new UserCredential();

  constructor(
    private http: HttpClient, 
    private router: Router,
    private iloginService: ILoginService,
    private snackBarService: SnackBarService,
    private el: ElementRef
  ) {}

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

  ngOnInit(): void {}

  onLogin(): void {
    this.iloginService.getLogin(this.credential).subscribe({
      next: (data: UserCredential) => {
        // Handle successful login
        if (data.message === "Success") {
          // Store JWT token in local storage
          localStorage.setItem('token', data.token);
          sessionStorage.setItem('user',JSON.stringify(data.user))
          // Navigate to the home page
          this.router.navigate(['dashboard']);
        } else {
          this.snackBarService.showError(data.message);
        
        }
      },
      error: (error: HttpErrorResponse) => {
        // Handle error response
        console.error('Login error:', error);
        // Extract and display the error message
        const errorMessage = error.error?.message || 'An unknown error occurred';
        this.snackBarService.showError(errorMessage);
      }
    });
  }

  logout(): void {
    localStorage.removeItem('token'); // Remove token on logout
    this.router.navigate(['login']);
  }
}
