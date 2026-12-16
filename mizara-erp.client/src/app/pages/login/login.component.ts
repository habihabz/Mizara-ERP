import { Component, OnInit, HostListener, ElementRef } from '@angular/core';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Router } from '@angular/router';
import { User } from '../../models/user.model';
import { ILoginService } from '../../services/ilogin.service';
import { UserCredential } from '../../models/usercredential.model';
import { SnackBarService } from '../../services/isnackbar.service';
import { IShopService } from '../../services/ishop.service';
import { ShopContextService } from '../../services/shop-context.service';
import { Shop } from '../../models/shop.model';

@Component({
  selector: 'app-login',
  templateUrl: './login.component.html',
  styleUrls: ['./login.component.css']
})
export class LoginComponent implements OnInit {
  user: User = new User();
  credential: UserCredential = new UserCredential();
  step: 'login' | 'shop' = 'login';
  shops: Shop[] = [];
  selectedShopId = 0;
  loggedInUser: any = null;

  constructor(
    private http: HttpClient,
    private router: Router,
    private iloginService: ILoginService,
    private snackBarService: SnackBarService,
    private ishopService: IShopService,
    private shopContext: ShopContextService,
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

  ngOnInit(): void {
    // Opening the login page (or /logout) ends the shop session
    this.shopContext.clear();
  }

  onLogin(): void {
    this.iloginService.getLogin(this.credential).subscribe({
      next: (data: UserCredential) => {
        // Handle successful login
        if (data.message === "Success") {
          // Store JWT token in local storage
          localStorage.setItem('token', data.token);
          sessionStorage.setItem('user',JSON.stringify(data.user))
          // Next step: choose the shop to work in (global for the session)
          this.loggedInUser = data.user;
          this.loadShops();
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

  // ─── Shop selection (step 2) ─────────────────────────────
  private loadShops(): void {
    this.ishopService.getShops().subscribe({
      next: (shops: Shop[]) => {
        this.shops = shops.filter(s => s.s_active_yn === 'Y');
        if (this.shops.length === 0) { this.snackBarService.showError('No active shop. Ask an admin to add one.'); return; }
        if (this.shops.length === 1) { this.chooseShop(this.shops[0]); return; }
        const last = this.shopContext.lastShopOf(this.loggedInUser?.u_id || 0);
        this.selectedShopId = this.shops.some(s => s.s_id === last) ? last : this.shops[0].s_id;
        this.step = 'shop';
      },
      error: () => this.snackBarService.showError('Could not load shops')
    });
  }

  chooseShop(shop?: Shop): void {
    const s = shop || this.shops.find(x => x.s_id === +this.selectedShopId);
    if (!s) { this.snackBarService.showError('Please select a shop'); return; }
    this.shopContext.set({ s_id: s.s_id, s_name: s.s_name }, this.loggedInUser?.u_id);
    // Desktop app: let the user pick Online ERP / Offline ERP (Qbizo) / website first
    this.router.navigate([(window as any).mizaraDesktop?.isDesktop ? 'start' : 'dashboard']);
  }

  backToLogin(): void {
    localStorage.removeItem('token');
    sessionStorage.removeItem('user');
    this.shopContext.clear();
    this.step = 'login';
  }

  logout(): void {
    localStorage.removeItem('token'); // Remove token on logout
    this.shopContext.clear();
    this.router.navigate(['login']);
  }
}
