import { NgModule } from '@angular/core';
import { BrowserModule } from '@angular/platform-browser';
import { HttpClientModule, HTTP_INTERCEPTORS } from '@angular/common/http';
import { FormsModule, ReactiveFormsModule } from '@angular/forms';
import { BrowserAnimationsModule } from '@angular/platform-browser/animations';
import { JwtModule, JwtModuleOptions } from '@auth0/angular-jwt';
import { AgGridModule } from 'ag-grid-angular';
import { DataTablesModule } from 'angular-datatables';
import { MatDatepickerModule } from '@angular/material/datepicker';
import { MatInputModule } from '@angular/material/input';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatButtonModule } from '@angular/material/button';
import { MatSnackBarModule } from '@angular/material/snack-bar';
import { MatCardModule } from '@angular/material/card';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { MatTabsModule } from '@angular/material/tabs';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { DateAdapter, NativeDateAdapter } from '@angular/material/core';

import { environment } from '../environments/environment';
import { AppRoutingModule } from './app-routing.module';
import { AppComponent } from './app.component';
import { AuthInterceptor } from './services/auth.interceptor';
import { LoadingInterceptor } from './Interceptor/loading.interceptor';

// Shared directives / grid renderers
import { Select2Directive } from './directives/select2.directive';
import { DateRangeDirective } from './directives/date-range.directive';
import { AdvancePayComponent } from './directives/advance-pay.component';
import { MonthPickerComponent } from './directives/month-picker.component';
import { ActionRendererComponent } from './directives/action.renderer';
import { ButtonsRendererComponent } from './directives/buttons.renderer';
import { DistinctFilterComponent } from './directives/distinct.filter';

// Shell
import { LayoutComponent } from './pages/layout/layout.component';
import { SidebarComponent } from './pages/layout/sidebar/sidebar.component';
import { TopnavComponent } from './pages/layout/topnav/topnav.component';
import { FooterComponent } from './pages/layout/footer/footer.component';
import { HeaderComponent } from './pages/layout/header/header.component';
import { LoadingSpinnerComponent } from './pages/loading-spinner/loading-spinner.component';
import { ServerErrorComponent } from './pages/server.error/server.error.component';
import { HomeComponent } from './pages/home/home.component';
import { DashboardComponent } from './pages/dashboard/dashboard.component';

// Auth
import { LoginComponent } from './pages/login/login.component';
import { ForgotPasswordComponent } from './pages/forgot-password/forgot-password.component';
import { ForgotUsernameComponent } from './pages/forgot-username/forgot-username.component';

// Administration
import { UsersComponent } from './pages/users/users.component';
import { RoleComponent } from './pages/role/role.component';
import { MenuComponent } from './pages/menu/menu.component';
import { MenuAllocationComponent } from './pages/menu.allocation/menu.allocation.component';
import { ConstantsComponent } from './pages/constants/constants.component';
import { ErrorLogComponent } from './pages/error.log/error.log.component';

// Master data & partners
import { MasterDataComponent } from './pages/master-data/master-data.component';
import { MakeComponent } from './pages/make/make.component';
import { ShopComponent } from './pages/shop/shop.component';
import { SuppliersComponent } from './pages/suppliers/suppliers.component';
import { CustomersComponent } from './pages/customers/customers.component';
import { EmployeesComponent } from './pages/employees/employees.component';
import { AttendanceComponent } from './pages/attendance/attendance.component';
import { PayrollReportComponent } from './pages/payroll-report/payroll-report.component';
import { StaffSalaryComponent } from './pages/staff-salary/staff-salary.component';
import { MobileMenuAllocationComponent } from './pages/mobile-menu-allocation/mobile-menu-allocation.component';
import { HrDashboardComponent } from './pages/hr-dashboard/hr-dashboard.component';
import { WebsiteContentComponent } from './pages/website-content/website-content.component';
import { WebImagePickerComponent } from './pages/website-content/web-image-picker.component';
import { WebsiteProductsComponent } from './pages/website-products/website-products.component';
import { WebsiteEnquiriesComponent } from './pages/website-enquiries/website-enquiries.component';

// Catalog (product master)
import { ProductsComponent } from './pages/products/products.component';
import { CategoriesComponent } from './pages/categories/categories.component';
import { BrandsComponent } from './pages/brands/brands.component';
import { AttributesComponent } from './pages/attributes/attributes.component';
import { ShopCustomersComponent } from './pages/shop-customers/shop-customers.component';
import { StartComponent } from './pages/start/start.component';
import { QbizoReportsComponent } from './pages/qbizo-reports/qbizo-reports.component';
import { QbizoCustomersComponent } from './pages/qbizo-customers/qbizo-customers.component';
import { QbizoItemsComponent } from './pages/qbizo-items/qbizo-items.component';
import { QbizoReorderComponent } from './pages/qbizo-reorder/qbizo-reorder.component';
import { QbizoPurchasesComponent } from './pages/qbizo-purchases/qbizo-purchases.component';
import { QbizoOverstockComponent } from './pages/qbizo-overstock/qbizo-overstock.component';
import { QbizoSlowMovingComponent } from './pages/qbizo-slow-moving/qbizo-slow-moving.component';
import { QbizoDeadStockComponent } from './pages/qbizo-dead-stock/qbizo-dead-stock.component';
import { QbizoNegativeStockComponent } from './pages/qbizo-negative-stock/qbizo-negative-stock.component';
import { QbizoLedgerComponent } from './pages/qbizo-ledger/qbizo-ledger.component';
import { QbizoSupplierPaymentsComponent } from './pages/qbizo-supplier-payments/qbizo-supplier-payments.component';
import { QbizoSupplierPaymentHistoryComponent } from './pages/qbizo-supplier-payment-history/qbizo-supplier-payment-history.component';
import { QbizoSalesInvoicesComponent } from './pages/qbizo-sales-invoices/qbizo-sales-invoices.component';
import { ItemPhotosComponent } from './pages/item-photos/item-photos.component';
import { QbizoCashBankComponent } from './pages/qbizo-cash-bank/qbizo-cash-bank.component';
import { ShopOrdersComponent } from './pages/shop-orders/shop-orders.component';

// Accounts
import { BankAccountsComponent } from './pages/bank-accounts/bank-accounts.component';
import { DailyCashComponent } from './pages/daily-cash/daily-cash.component';
import { ExpensesComponent } from './pages/expenses/expenses.component';
import { BankLedgerComponent } from './pages/bank-ledger/bank-ledger.component';
import { MoneyBookComponent } from './pages/money-book/money-book.component';
import { PurchaseMoneyComponent } from './pages/purchase-money/purchase-money.component';
import { CountryCodesComponent } from './pages/country.codes/country.codes.component';

// AI assistant
import { ChatComponent } from './pages/chat/chat.component';
import { CanvasComponent } from './pages/canvas/canvas.component';
import { AiRulesComponent } from './pages/ai-rules/ai-rules.component';
import { TableDetailComponent } from './pages/ai.table.info/table.detail.component';

// Define a function to get the token
export function tokenGetter() {
  return localStorage.getItem('token');
}

// Define the JWT configuration statically
const jwtConfig: JwtModuleOptions = {
  config: {
    tokenGetter: tokenGetter,
    allowedDomains: [environment.serverHostAddress.replace(/^https?:\/\//, '')],
    disallowedRoutes: [`${environment.serverHostAddress}/auth/`],
  }
};

@NgModule({
  declarations: [
    AppComponent,
    Select2Directive,
    DateRangeDirective,
    MonthPickerComponent,
    AdvancePayComponent,
    ActionRendererComponent,
    ButtonsRendererComponent,
    DistinctFilterComponent,
    LayoutComponent,
    SidebarComponent,
    TopnavComponent,
    FooterComponent,
    HeaderComponent,
    LoadingSpinnerComponent,
    ServerErrorComponent,
    HomeComponent,
    DashboardComponent,
    LoginComponent,
    ForgotPasswordComponent,
    ForgotUsernameComponent,
    UsersComponent,
    RoleComponent,
    MenuComponent,
    MenuAllocationComponent,
    ConstantsComponent,
    ErrorLogComponent,
    MasterDataComponent,
    MakeComponent,
    ShopComponent,
    SuppliersComponent,
    CustomersComponent,
    EmployeesComponent,
    AttendanceComponent,
    PayrollReportComponent,
    StaffSalaryComponent,
    MobileMenuAllocationComponent,
    HrDashboardComponent,
    WebsiteContentComponent,
    WebImagePickerComponent,
    WebsiteProductsComponent,
    WebsiteEnquiriesComponent,
    ProductsComponent,
    CategoriesComponent,
    BrandsComponent,
    AttributesComponent,
    ShopCustomersComponent,
    ShopOrdersComponent,
    StartComponent,
    QbizoReportsComponent,
    ItemPhotosComponent,
    QbizoCustomersComponent,
    QbizoItemsComponent,
    QbizoReorderComponent,
    QbizoPurchasesComponent,
    QbizoOverstockComponent,
    QbizoSlowMovingComponent,
    QbizoDeadStockComponent,
    QbizoNegativeStockComponent,
    QbizoLedgerComponent,
    QbizoSupplierPaymentsComponent,
    QbizoSupplierPaymentHistoryComponent,
    QbizoSalesInvoicesComponent,
    QbizoCashBankComponent,
    BankAccountsComponent,
    DailyCashComponent,
    ExpensesComponent,
    BankLedgerComponent,
    MoneyBookComponent,
    PurchaseMoneyComponent,
    CountryCodesComponent,
    ChatComponent,
    CanvasComponent,
    AiRulesComponent,
    TableDetailComponent
  ],
  imports: [
    BrowserModule,
    HttpClientModule,
    FormsModule,
    AppRoutingModule,
    AgGridModule,
    JwtModule.forRoot(jwtConfig),
    DataTablesModule,
    MatDatepickerModule,
    MatFormFieldModule,
    MatInputModule,
    MatButtonModule,
    BrowserAnimationsModule,
    ReactiveFormsModule,
    MatSnackBarModule,
    MatCardModule,
    MatSlideToggleModule,
    MatTabsModule,
    MatProgressBarModule
  ],
  providers: [
    {
      provide: HTTP_INTERCEPTORS,
      useClass: AuthInterceptor,
      multi: true,
    },
    {
      provide: HTTP_INTERCEPTORS,
      useClass: LoadingInterceptor,
      multi: true
    },
    {
      provide: DateAdapter,
      useClass: NativeDateAdapter, // Replace this with your custom date adapter if needed
    }
  ],
  bootstrap: [AppComponent]
})
export class AppModule { }
