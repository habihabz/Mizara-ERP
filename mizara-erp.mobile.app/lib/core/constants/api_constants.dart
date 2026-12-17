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

  // Lookups
  static const String shopsEndpoint = '/api/Shop/getShops';
  static const String suppliersEndpoint = '/api/Supplier/getSuppliers';
  static const String bankAccountsEndpoint = '/api/BankAccount/getBankAccounts';
}
