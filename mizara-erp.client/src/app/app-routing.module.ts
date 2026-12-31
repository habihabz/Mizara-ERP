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
import { EmployeesComponent } from './pages/employees/employees.component';
import { AttendanceComponent } from './pages/attendance/attendance.component';
import { PayrollReportComponent } from './pages/payroll-report/payroll-report.component';
import { StaffSalaryComponent } from './pages/staff-salary/staff-salary.component';
import { MobileMenuAllocationComponent } from './pages/mobile-menu-allocation/mobile-menu-allocation.component';
import { HrDashboardComponent } from './pages/hr-dashboard/hr-dashboard.component';
import { WebsiteContentComponent } from './pages/website-content/website-content.component';
import { WebsiteProductsComponent } from './pages/website-products/website-products.component';
import { WebsiteEnquiriesComponent } from './pages/website-enquiries/website-enquiries.component';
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
import { BankAccountsComponent } from './pages/bank-accounts/bank-accounts.component';
import { DailyCashComponent } from './pages/daily-cash/daily-cash.component';
import { ExpensesComponent } from './pages/expenses/expenses.component';
import { BankLedgerComponent } from './pages/bank-ledger/bank-ledger.component';
import { MoneyBookComponent } from './pages/money-book/money-book.component';
import { PurchaseMoneyComponent } from './pages/purchase-money/purchase-money.component';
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
      { path: 'mobile-menu-allocation', component: MobileMenuAllocationComponent },
      { path: 'constants', component: ConstantsComponent },
      { path: 'error-logs', component: ErrorLogComponent },

      // Master data & partners
      { path: 'master-data', component: MasterDataComponent },
      { path: 'make', component: MakeComponent },
      { path: 'shops', component: ShopComponent },
      { path: 'suppliers', component: SuppliersComponent },
      { path: 'customers', component: CustomersComponent },
      { path: 'employees', component: EmployeesComponent },
      { path: 'attendance', component: AttendanceComponent },
      { path: 'payroll-report', component: PayrollReportComponent },
      { path: 'salary-sheet', component: StaffSalaryComponent, data: { tab: 'sheet' } },
      { path: 'salary-advances', component: StaffSalaryComponent, data: { tab: 'advances' } },
      { path: 'staff-purchases', component: StaffSalaryComponent, data: { tab: 'purchases' } },
      { path: 'salary-additions', component: StaffSalaryComponent, data: { tab: 'additions' } },
      { path: 'hr-dashboard', component: HrDashboardComponent },
      { path: 'website-content', component: WebsiteContentComponent },
      { path: 'website-products', component: WebsiteProductsComponent },
      { path: 'website-enquiries', component: WebsiteEnquiriesComponent },

      // Catalog (product master)
      { path: 'products', component: ProductsComponent },
      { path: 'categories', component: CategoriesComponent },
      { path: 'brands', component: BrandsComponent },
      { path: 'attributes', component: AttributesComponent },

      // Online shop
      { path: 'shop-customers', component: ShopCustomersComponent },
      { path: 'shop-orders', component: ShopOrdersComponent },

      // Desktop start chooser + offline ERP (Qbizo) reports
      { path: 'start', component: StartComponent },
      { path: 'qbizo-reports', component: QbizoReportsComponent },
      { path: 'qbizo-margins', component: QbizoReportsComponent, data: { tab: 'margins', title: 'Item Margins & Stock' } },
      { path: 'qbizo-forecast', component: QbizoReportsComponent, data: { tab: 'forecast', title: 'Purchase Forecast' } },
      { path: 'qbizo-sales-mix', component: QbizoReportsComponent, data: { tab: 'mix', title: 'Sales by Category, Group & Brand' } },
      { path: 'qbizo-item-photos', component: ItemPhotosComponent },
      { path: 'qbizo-supplier-sales', component: QbizoReportsComponent, data: { tab: 'suppliers', title: 'Sales by Supplier' } },
      { path: 'qbizo-offers', component: QbizoReportsComponent, data: { tab: 'offers', title: 'Weekly Offer Picker' } },
      { path: 'qbizo-ageing', component: QbizoReportsComponent, data: { tab: 'ageing', title: 'Stock Ageing' } },
      { path: 'qbizo-customers', component: QbizoCustomersComponent },
      { path: 'qbizo-items', component: QbizoItemsComponent },
      { path: 'qbizo-reorder', component: QbizoReorderComponent },
      { path: 'qbizo-purchases', component: QbizoPurchasesComponent },
      { path: 'qbizo-overstock', component: QbizoOverstockComponent },
      { path: 'qbizo-slow-moving', component: QbizoSlowMovingComponent },
      { path: 'qbizo-dead-stock', component: QbizoDeadStockComponent },
      { path: 'qbizo-negative-stock', component: QbizoNegativeStockComponent },
      { path: 'qbizo-ledger', component: QbizoLedgerComponent },
      { path: 'qbizo-supplier-payments', component: QbizoSupplierPaymentsComponent },
      { path: 'qbizo-supplier-payment-history', component: QbizoSupplierPaymentHistoryComponent },
      { path: 'qbizo-sales-invoices', component: QbizoSalesInvoicesComponent },
      { path: 'qbizo-cash-bank', component: QbizoCashBankComponent },

      // Accounts
      { path: 'bank-accounts', component: BankAccountsComponent },
      { path: 'daily-cash', component: DailyCashComponent },
      { path: 'expenses', component: ExpensesComponent },
      { path: 'purchase-money', component: PurchaseMoneyComponent },
      { path: 'bank-ledger', component: BankLedgerComponent },
      { path: 'money-book', component: MoneyBookComponent },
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
