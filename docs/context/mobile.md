# Mobile App (`mizara-erp.mobile.app`)

- Flutter 3.x, Dart `^3.11.3`; deps `provider`, `http`, `shared_preferences`, `intl`. Package `erp_mobile_app`; app id `com.mizara.erp_mobile_app` (Android/Linux), `com.mizara.erpMobileApp` (iOS/macOS); name "Mizara ERP".
- **Structure** (`lib/`): `core/constants/api_constants.dart` · `core/services/` (`api_service.dart`, `storage_service.dart`, `navigation_service.dart`) · `core/theme/app_theme.dart` · `core/utils/jwt_helper.dart` · `models/` (user, menu, chat) · `providers/` (auth, chat) · `screens/` (splash, auth, dashboard, menu, chat (+ `widgets/ai_chart_widget.dart`, `ai_table_widget.dart`), settings).
- **Dashboard**: bottom nav *Dashboard / Menus*, AI Assistant FAB, quick-workflow tiles, placeholder card for shop KPIs.
- **Networking**: always via `ApiService` (adds `Authorization: Bearer` + `X-Mobile-Key`). Endpoints are constants in `ApiConstants` (`/api/Login/getlogin`, `/api/Menu/getMenusByRole`, `/api/Chat/ask`, …). `ApiConstants.mobileApiKey` = server `MobileApp:ApiKey`.
- **Server**: default `defaultProductionUrl` (placeholder until deployed); Settings can switch to `https://localhost:7299` or emulator `https://10.0.2.2:7299`.
- **State**: one `ChangeNotifier` provider per feature, registered in `main.dart`; consume via `Provider`/`Consumer`.
- **Theme** (`AppTheme`, Material 3, Roboto): primary `#0F766E`, light `#14B8A6`, dark `#115E59`, accent `#059669`; background `#F8FAFC`, surfaceMuted `#F1F5F9`, border `#E2E8F0`; text `#0F172A` / `#64748B` / `#94A3B8`; success `#10B981`, warning `#F59E0B`, danger `#EF4444`, info `#3B82F6`. Logo `assets/images/mizara-logo.png`.
- **Responsive**: amounts/labels wrap or scale (`Wrap`, `Flexible`, `FittedBox`) — never overlap on narrow screens. Reports = list screen → details screen.
- Commands: `flutter pub get`, `flutter analyze && flutter test`, `flutter run`, `flutter build apk --release`.
