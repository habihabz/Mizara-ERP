import { Component, OnDestroy, OnInit, ViewEncapsulation } from '@angular/core';
import { User } from '../../../models/user.model';
import { IuserService } from '../../../services/iuser.service';
import { Router } from '@angular/router';
import { DbResult } from '../../../models/dbresult.model';
import { SnackBarService } from '../../../services/isnackbar.service';
import { IShopService } from '../../../services/ishop.service';
import { ShopContextService } from '../../../services/shop-context.service';
import { Shop } from '../../../models/shop.model';
import { IShopOrderService } from '../../../services/ishop-order.service';
import { ChatPanelService } from '../../../services/chat-panel.service';
declare var $: any;

@Component({
  selector: 'app-topnav',
  templateUrl: './topnav.component.html',
  styleUrl: './topnav.component.css',
  encapsulation: ViewEncapsulation.None 
})
export class TopnavComponent implements OnInit, OnDestroy {
  /** Online-shop orders waiting for staff (status Placed) — bell in the top bar. */
  newOrders = 0;
  isDesktop = !!(window as any).mizaraDesktop?.isDesktop;
  private orderTimer: any;
  currentUser: User = new User();
  newpassword:string ='';
  shops: Shop[] = [];
  constructor(
    private iuserService: IuserService,
    private snackBarService: SnackBarService,
    private ishopService: IShopService,
    public shopContext: ShopContextService,
    private ishopOrder: IShopOrderService,
    private router: Router,
    public chatPanel: ChatPanelService

  ) {
    this.currentUser = iuserService.getCurrentUser();
    if(this.currentUser.u_id==0 ||!this.currentUser) {
      this.router.navigate(['login']);
    }
  }

  get canSwitch(): boolean { return this.shopContext.canSwitch(this.currentUser); }

  ngOnInit(): void {
    if (!this.currentUser?.u_id) return;
    this.checkOrders();
    this.orderTimer = setInterval(() => { if (document.visibilityState === 'visible') this.checkOrders(); }, 60000);
    // Shops are needed for the admin switcher, or when no shop was chosen for this session yet
    if (this.canSwitch || !this.shopContext.shopId) {
      this.ishopService.getShops().subscribe((data: Shop[]) => {
        this.shops = data.filter(s => s.s_active_yn === 'Y');
        if (!this.shopContext.shopId) {
          if (this.shops.length === 1) this.pickShop(this.shops[0]);
          else setTimeout(() => $('#selectShopModal').modal('show'));
        }
      });
    }
  }

  ngOnDestroy(): void { clearInterval(this.orderTimer); }

  checkOrders(): void {
    this.ishopOrder.getCounts().subscribe(list => this.newOrders = list.find(x => x.status === 'Placed')?.cnt || 0, () => { /* menu not allowed / offline */ });
  }

  pickShop(s: Shop): void {
    this.shopContext.set({ s_id: s.s_id, s_name: s.s_name }, this.currentUser.u_id);
    $('#selectShopModal').modal('hide');
  }

  /** Admin only: every page listens to the shop context and reloads for the new shop. */
  switchShop(s: Shop): void {
    if (!this.canSwitch || s.s_id === this.shopContext.shopId) return;
    this.shopContext.set({ s_id: s.s_id, s_name: s.s_name }, this.currentUser.u_id);
    $('.modal.show').modal('hide');     // close any half-filled form opened for the previous shop
    this.snackBarService.showSuccess(`Now working in ${s.s_name}`);
  }
  openMyPasswordModal(){
    $('#mypasswordResetModal').modal('show');
  }

  updateUserPassword(){
    if(this.newpassword!=''){
    this.currentUser.u_password=this.newpassword;
    this.currentUser.u_cre_by = this.currentUser.u_id;
    this.iuserService.updateUserPassword(this.currentUser).subscribe(
      (result: DbResult) => {
        if(result.message=="Success"){
          this.newpassword='';
          $('#mypasswordResetModal').modal('hide');
          this.snackBarService.showSuccess("Updated Successfully Please Login Again ");
          localStorage.removeItem('token');
          this.router.navigate(['login']);
        }
        else
        {
          this.snackBarService.showError("New Password Cannot be Empty !!");
        }
        
      },
      (error: any) => {
        console.error('Error fetching user', error);
      }
    );
    }else{

    }
  }

  toggleClicked() {
    if (typeof $ !== 'undefined') {
      const $BODY = $('body');
      const $SIDEBAR_MENU = $('#sidebar-menu');

      if ($BODY.hasClass('nav-md')) {
        $SIDEBAR_MENU.find('li.active ul').hide();
        $SIDEBAR_MENU.find('li.active').addClass('active-sm').removeClass('active');
      } else {
        $SIDEBAR_MENU.find('li.active-sm ul').show();
        $SIDEBAR_MENU.find('li.active-sm').addClass('active').removeClass('active-sm');
      }

      $BODY.toggleClass('nav-md nav-sm');
    }
  }
}
