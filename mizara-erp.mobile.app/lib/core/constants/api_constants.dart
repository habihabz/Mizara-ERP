class ApiConstants {
  // Mobile Application Unique API Key Constant (must match MobileApp:ApiKey in the server's appsettings.json)
  static const String mobileApiKeyHeader = 'X-Mobile-Key';
  static const String mobileApiKey = 'MIZARA-MOBILE-KEY-4c4bf6bfa2d1b7b7';

  // Production ERP server (VPS, behind Nginx)
  static const String defaultProductionUrl = 'https://erp.mizarafancy.com';
  static const String defaultLocalUrl = 'https://localhost:7299';
  static const String defaultAndroidEmulatorUrl = 'https://10.0.2.2:7299';

  static String get defaultBaseUrl => defaultProductionUrl;

  // API Endpoints
  static const String loginEndpoint = '/api/Login/getlogin';
  static const String refreshTokenEndpoint = '/api/Login/refreshToken';
  static const String logoutEndpoint = '/api/Login/logout';
  static const String getMenusByRoleEndpoint = '/api/Menu/getMenusByRole';
  static const String myMobileMenusEndpoint = '/api/MobileMenu/getMyMobileMenus';
  static const String getMasterDatasByTypeEndpoint =
      '/api/MasterData/getMasterDatasByType';

  // AI Chat Assistant Endpoints
  static const String chatAskEndpoint = '/api/Chat/ask';
  static const String chatSavePromptEndpoint = '/api/Chat/savePrompt';
  static const String chatClearSavedPromptEndpoint = '/api/Chat/clearSavedPrompt';
  static const String chatReportPromptEndpoint = '/api/Chat/reportPrompt';
  static const String chatGetMySavedChatsEndpoint = '/api/Chat/getMySavedChats';

  // Dashboard
  static const String mobileDashboardEndpoint = '/api/Report/getMobileDashboard';

  // Shop (counter) sales from the offline ERP, Qbizo: named read-only reports
  static const String qbizoReportEndpoint = '/api/Qbizo/getReport';

  // Qbizo customers: WhatsApp community invites (screen qbizo_customers) and settings constants
  static const String whatsAppInvitesEndpoint = '/api/WhatsAppInvite/getWhatsAppInvites';
  static const String whatsAppInviteSaveEndpoint = '/api/WhatsAppInvite/createOrUpdateWhatsAppInvite';
  static const String whatsAppInviteDeleteEndpoint = '/api/WhatsAppInvite/deleteWhatsAppInvite';
  static const String constantByKeyEndpoint = '/api/Constant/getConstantByKey';

  // Purchase entry (Purchase Money)
  static const String purchaseListEndpoint = '/api/PurchaseAdvance/getPurchaseAdvances';
  static const String purchaseGetEndpoint = '/api/PurchaseAdvance/getPurchaseAdvance';
  static const String purchaseBillsEndpoint = '/api/PurchaseAdvance/getPurchaseAdvanceBills';
  static const String purchaseExpensesEndpoint = '/api/PurchaseAdvance/getPurchaseAdvanceExpenses';
  static const String purchaseSaveEndpoint = '/api/PurchaseAdvance/createOrUpdatePurchaseAdvance';
  static const String purchaseDeleteEndpoint = '/api/PurchaseAdvance/deletePurchaseAdvance';
  static const String purchaseUploadBillEndpoint = '/api/PurchaseAdvance/uploadBill';
  static const String purchaseBillFileEndpoint = '/api/PurchaseAdvance/getBillFile';

  // Expenses (same API as the web Expenses page)
  static const String expenseListEndpoint = '/api/Expense/getExpenses';
  static const String expenseGetEndpoint = '/api/Expense/getExpense';
  static const String expenseSaveEndpoint = '/api/Expense/createOrUpdateExpense';
  static const String expenseDeleteEndpoint = '/api/Expense/deleteExpense';

  // Staff: employees, attendance, salary sheet, advances, staff purchases (same API as the web HR pages)
  static const String employeesEndpoint = '/api/Employee/getEmployees';
  static const String attendanceListEndpoint = '/api/Attendance/getAttendances';
  static const String attendanceSaveEndpoint = '/api/Attendance/createOrUpdateAttendance';
  static const String attendanceDeleteEndpoint = '/api/Attendance/deleteAttendance';
  // Staff self-service (own attendance / pay / payslips), salary release, supervisor check
  static const String myStaffHomeEndpoint = '/api/StaffSelf/getMyStaffHome';
  static const String startMyAttendanceEndpoint = '/api/StaffSelf/startMyAttendance';
  static const String endMyAttendanceEndpoint = '/api/StaffSelf/endMyAttendance';
  static const String salarySlipEndpoint = '/api/StaffSelf/getSalarySlip';
  static const String releaseSalaryEndpoint = '/api/StaffSelf/releaseSalary';
  static const String unreleaseSalaryEndpoint = '/api/StaffSelf/unreleaseSalary';
  static const String amISupervisorEndpoint = '/api/StaffSelf/amISupervisor';
  static const String attendanceBoardEndpoint = '/api/StaffSelf/getAttendanceBoard';
  static const String salarySheetEndpoint = '/api/StaffSalary/getSalarySheet';
  static const String salaryAdvancesEndpoint = '/api/StaffSalary/getSalaryAdvances';
  static const String salaryAdvanceSaveEndpoint = '/api/StaffSalary/createOrUpdateSalaryAdvance';
  static const String salaryAdvanceDeleteEndpoint = '/api/StaffSalary/deleteSalaryAdvance';
  static const String salaryAdditionsEndpoint = '/api/StaffSalary/getSalaryAdditions';
  static const String salaryAdditionSaveEndpoint = '/api/StaffSalary/createOrUpdateSalaryAddition';
  static const String salaryAdditionDeleteEndpoint = '/api/StaffSalary/deleteSalaryAddition';
  static const String staffPurchasesEndpoint = '/api/StaffSalary/getStaffPurchases';
  static const String staffPurchaseSaveEndpoint = '/api/StaffSalary/createOrUpdateStaffPurchase';
  static const String staffPurchaseDeleteEndpoint = '/api/StaffSalary/deleteStaffPurchase';

  // Lookups
  static const String shopsEndpoint = '/api/Shop/getShops';
  static const String shopDocumentsEndpoint = '/api/Shop/getShopDocuments';
  static const String shopDocumentLinkEndpoint = '/api/Shop/getShopDocumentLink';
  static const String suppliersEndpoint = '/api/Supplier/getSuppliers';
  static const String bankAccountsEndpoint = '/api/BankAccount/getBankAccounts';

  // Money book (cash box, change, petty cash, savings, banks, owner's money)
  static const String moneyPotsEndpoint = '/api/MoneyBook/getMoneyPots';
  static const String moneyBookEndpoint = '/api/MoneyBook/getMoneyBook';
  static const String moneyJournalEndpoint = '/api/MoneyBook/getMoneyBookJournal';
  static const String moneyNotesEndpoint = '/api/MoneyBook/getMoneyNotes';
  static const String dailyCashListEndpoint = '/api/DailyCash/getDailyCashList';
  static const String dailyCashGetEndpoint = '/api/DailyCash/getDailyCash';
  static const String dailyCashBanksEndpoint = '/api/DailyCash/getDailyCashBanks';
  static const String dailyCashSaveEndpoint = '/api/DailyCash/createOrUpdateDailyCash';
  static const String collectionAccountEndpoint = '/api/DailyCash/getCollectionAccount';
  static const String collectionAccountSaveEndpoint = '/api/DailyCash/setCollectionAccount';
  static const String moneyEntryEndpoint = '/api/MoneyBook/getMoneyEntry';
  static const String moneyEntrySaveEndpoint = '/api/MoneyBook/createOrUpdateMoneyEntry';
  static const String moneyEntryDeleteEndpoint = '/api/MoneyBook/deleteMoneyEntry';
}
