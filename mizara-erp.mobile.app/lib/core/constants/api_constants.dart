class ApiConstants {
  // Mobile Application Unique API Key Constant (must match MobileApp:ApiKey in the server's appsettings.json)
  static const String mobileApiKeyHeader = 'X-Mobile-Key';
  static const String mobileApiKey = 'MIZARA-MOBILE-KEY-4c4bf6bfa2d1b7b7';

  // Production ERP Server (Azure) — replace with the deployed Mizara API URL
  static const String defaultProductionUrl =
      'https://YOUR-MIZARA-API.azurewebsites.net';
  static const String defaultLocalUrl = 'https://localhost:7299';
  static const String defaultAndroidEmulatorUrl = 'https://10.0.2.2:7299';

  static String get defaultBaseUrl => defaultProductionUrl;

  // API Endpoints
  static const String loginEndpoint = '/api/Login/getlogin';
  static const String getMenusByRoleEndpoint = '/api/Menu/getMenusByRole';
  static const String getMasterDatasByTypeEndpoint =
      '/api/MasterData/getMasterDatasByType';

  // AI Chat Assistant Endpoints
  static const String chatAskEndpoint = '/api/Chat/ask';
  static const String chatSavePromptEndpoint = '/api/Chat/savePrompt';
  static const String chatClearSavedPromptEndpoint = '/api/Chat/clearSavedPrompt';
  static const String chatReportPromptEndpoint = '/api/Chat/reportPrompt';
  static const String chatGetMySavedChatsEndpoint = '/api/Chat/getMySavedChats';
}
