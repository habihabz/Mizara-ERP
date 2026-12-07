
import { Component, ViewEncapsulation } from '@angular/core';
import { User } from '../../../models/user.model';
import { IuserService } from '../../../services/iuser.service';
import { Router } from '@angular/router';
import { DbResult } from '../../../models/dbresult.model';
import { SnackBarService } from '../../../services/isnackbar.service';
declare var $: any;

@Component({
  selector: 'app-topnav',
  templateUrl: './topnav.component.html',
  styleUrl: './topnav.component.css',
  encapsulation: ViewEncapsulation.None 
})
export class TopnavComponent {
  currentUser: User = new User();
  newpassword:string ='';
  constructor(
    private iuserService: IuserService,
    private snackBarService: SnackBarService,
    private router: Router 
  
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if(this.currentUser.u_id==0 ||!this.currentUser) { 
      this.router.navigate(['login']);
    }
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
