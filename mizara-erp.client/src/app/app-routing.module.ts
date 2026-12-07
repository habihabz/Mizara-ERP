import { NgModule } from '@angular/core';
import { RouterModule, Routes } from '@angular/router';
import { LayoutComponent } from './pages/layout/layout.component';
import { ServerErrorComponent } from './pages/server.error/server.error.component';
import { HomeComponent } from './pages/home/home.component';
import { DashboardComponent } from './pages/dashboard/dashboard.component';
import { LoginComponent } from './pages/login/login.component';
import { ForgotPasswordComponent } from './pages/forgot-password/forgot-password.component';
import { ForgotUsernameComponent } from './pages/forgot-username/forgot-username.component';
import { UsersComponent } from './pages/users/users.component';
import { RoleComponent } from './pages/role/role.component';
import { MenuComponent } from './pages/menu/menu.component';
import { MenuAllocationComponent } from './pages/menu.allocation/menu.allocation.component';
import { ConstantsComponent } from './pages/constants/constants.component';
import { ErrorLogComponent } from './pages/error.log/error.log.component';
import { MasterDataComponent } from './pages/master-data/master-data.component';
import { MakeComponent } from './pages/make/make.component';
import { ShopComponent } from './pages/shop/shop.component';
import { SuppliersComponent } from './pages/suppliers/suppliers.component';
import { CustomersComponent } from './pages/customers/customers.component';
import { CountryCodesComponent } from './pages/country.codes/country.codes.component';
import { AiRulesComponent } from './pages/ai-rules/ai-rules.component';
import { TableDetailComponent } from './pages/ai.table.info/table.detail.component';

const routes: Routes = [
  { path: '', redirectTo: 'login', pathMatch: 'full' },
  { path: 'login', component: LoginComponent },
  { path: 'logout', component: LoginComponent },
  { path: 'server-error', component: ServerErrorComponent },
  { path: 'forgot-password', component: ForgotPasswordComponent },
  { path: 'forgot-username', component: ForgotUsernameComponent },
  {
    // Every authenticated page is a child of the layout (sidebar + top nav).
    // Route path = page folder name = Menus.m_link.
    path: '',
    component: LayoutComponent,
    children: [
      { path: 'dashboard', component: DashboardComponent },
      { path: 'home', component: HomeComponent },

      // Administration
      { path: 'users', component: UsersComponent },
      { path: 'roles', component: RoleComponent },
      { path: 'menus', component: MenuComponent },
      { path: 'menuallocation', component: MenuAllocationComponent },
      { path: 'constants', component: ConstantsComponent },
      { path: 'error-logs', component: ErrorLogComponent },

      // Master data & partners
      { path: 'master-data', component: MasterDataComponent },
      { path: 'make', component: MakeComponent },
      { path: 'shops', component: ShopComponent },
      { path: 'suppliers', component: SuppliersComponent },
      { path: 'customers', component: CustomersComponent },
      { path: 'country-codes', component: CountryCodesComponent },

      // AI assistant
      { path: 'ai-rules', component: AiRulesComponent },
      { path: 'table-details', component: TableDetailComponent },
    ]
  }
];

@NgModule({
  imports: [RouterModule.forRoot(routes)],
  exports: [RouterModule]
})
export class AppRoutingModule { }
