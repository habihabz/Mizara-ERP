import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/services/session_service.dart';
import '../core/services/storage_service.dart';
import '../core/services/navigation_service.dart';
import '../core/utils/jwt_helper.dart';
import '../models/user_model.dart';
import '../models/menu_model.dart';
import '../models/mobile_menu.dart';
import '../core/services/update_service.dart';

class AuthProvider extends ChangeNotifier {
  bool _isLoading = false;
  String? _errorMessage;
  User? _currentUser;
  String? _token;
  bool _remembered = false; // a refresh token is stored ("remember me")
  List<MenuWrapper> _menus = [];

  /// Allowed app screens in order; null = not known yet (no screen is shown until the server, or the copy saved at the
  /// last sign-in, says which ones the role has).
  List<MobileScreen>? _screens;
  bool _screensLoading = false;
  String _serverUrl = ApiConstants.defaultProductionUrl;

  AuthProvider() {
    _initSessionListener();
  }

  void _initSessionListener() {
    ApiService.onSessionExpired = (reason) async {
      await logout();
      NavigationService.navigateToLogin(reason: reason);
    };
    // a remembered session was renewed in the background: keep the UI in step
    SessionService.onRenewed = (token, user) {
      _token = token;
      _currentUser = user;
      notifyListeners();
    };
  }

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  User? get currentUser => _currentUser;
  String? get token => _token;
  bool get isAuthenticated =>
      _token != null &&
      _token!.isNotEmpty &&
      _currentUser != null &&
      (_remembered || !JwtHelper.isTokenExpired(_token));
  List<MenuWrapper> get menus => _menus;

  /// Screens the user may open, in order: only the role's allocation (none until it is known, never "all").
  List<MobileScreen> get screens => (_screens ?? const <MobileScreen>[]).where((s) => _supervisorOk(s.key)).toList();
  bool can(String key) => _screens != null && _supervisorOk(key) && _screens!.any((s) => s.key == key);

  /// False until the role's screens are known (the home page shows "Loading your screens" with a retry).
  bool get screensKnown => _screens != null;
  bool get screensLoading => _screensLoading;

  /// Admin or StaffSupervisor option: may see / enter every staff member's attendance and salary (null = not known yet).
  bool? _supervisor;
  bool get isStaffSupervisor => _supervisor ?? false;

  /// Admin, StaffSupervisor or AttendanceManager option: may see / fix every staff member's attendance.
  bool? _attendanceManager;
  bool get canManageAttendance => _attendanceManager ?? isStaffSupervisor;

  /// Staff-wide screens need the supervisor / attendance answer from the server first (hidden until then).
  bool _supervisorOk(String key) {
    if (key == 'attendance') return (_attendanceManager ?? _supervisor) == true;
    return _supervisor == true || !MobileScreen.supervisorKeys.contains(key);
  }

  bool canAny(List<String> keys) => keys.any(can);
  String get serverUrl => _serverUrl;
  bool get isProduction => _serverUrl == ApiConstants.defaultProductionUrl;

  Future<void> init() async {
    _serverUrl = await StorageService.getServerUrl();
    _token = await StorageService.getToken();
    _currentUser = await StorageService.getUser();

    _remembered = await StorageService.getRefreshToken() != null;
    // JWT expired or about to: renew it from the remembered session ("remember me")
    if (_token != null && JwtHelper.isTokenExpired(_token, buffer: SessionService.renewBefore)) {
      try {
        final renewed = await SessionService.renew();
        if (renewed != null) {
          _token = renewed;
          _currentUser = await StorageService.getUser();
        } else if (JwtHelper.isTokenExpired(_token)) {
          await logout();
          return;
        }
      } on SessionOfflineException {
        // Offline: keep a remembered session (it renews once the server is reachable);
        // without one, an expired token means signing in again.
        if (JwtHelper.isTokenExpired(_token) && await StorageService.getRefreshToken() == null) {
          await logout();
          return;
        }
      }
    }

    if (isAuthenticated) {
      // the screens saved at the last sign-in show at once; the server's answer replaces them
      final saved = await StorageService.getScreens(_currentUser!.id);
      if (saved != null) _screens = _parseScreens(saved);
      // Refresh menus in background
      loadMenus();
      loadMobileMenus();
    }
    notifyListeners();
  }

  Future<void> setServerUrl(String newUrl) async {
    final trimmed = newUrl.trim();
    if (trimmed.isEmpty || trimmed == ApiConstants.defaultProductionUrl) {
      _serverUrl = ApiConstants.defaultProductionUrl;
      await StorageService.clearServerUrl();
    } else {
      _serverUrl = trimmed;
      await StorageService.saveServerUrl(_serverUrl);
    }
    notifyListeners();
  }

  /// [remember] = stay signed in (the server also returns a refresh token, renewed automatically).
  Future<bool> login(String username, String password, {bool remember = true}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await ApiService.post(
        ApiConstants.loginEndpoint,
        body: {
          'username': username.trim(),
          'password': password,
          'remember': remember,
          'device': SessionService.deviceLabel,
        },
        requiresAuth: false,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body);
        final creds = Credentials.fromJson(data);

        if (creds.token.isNotEmpty && creds.user != null) {
          _token = creds.token;
          _currentUser = creds.user;

          await StorageService.saveToken(_token!);
          await StorageService.saveRefreshToken(remember ? data['refreshToken']?.toString() : null);
          _remembered = await StorageService.getRefreshToken() != null;
          await StorageService.saveUser(_currentUser!);
          await StorageService.saveUsername(username.trim());

          // the role's screens first, so the home page never opens with screens the role does not have
          _screens = null;
          await loadMobileMenus();
          _isLoading = false;
          notifyListeners();

          // Fetch menus for the user's role
          await loadMenus();
          return true;
        } else {
          _errorMessage = creds.message.isNotEmpty ? creds.message : 'Invalid response from server.';
        }
      } else if (response.statusCode == 401) {
        try {
          final data = jsonDecode(response.body);
          _errorMessage = data['message'] ?? 'Invalid username or password.';
        } catch (_) {
          _errorMessage = 'Invalid username or password.';
        }
      } else {
        _errorMessage = 'Server error (${response.statusCode}). Please check server configuration.';
      }
    } catch (e) {
      final errStr = e.toString();
      if (errStr.contains('Failed to fetch') || errStr.contains('XMLHttpRequest')) {
        // Browsers report every unreachable server this way (wrong URL, server down, untrusted
        // certificate, or a real CORS block), so name the server and the usual causes.
        _errorMessage =
            'Could not reach the server at $_serverUrl.\n'
            '• Check the address in Server Settings and that the server is running.\n'
            '• Local https://localhost:7299 in a browser: trust the dev certificate '
            '(dotnet dev-certs https --trust).';
      } else {
        _errorMessage = 'Connection failed: ${e.toString().replaceAll('Exception:', '').trim()}';
      }
    }

    _isLoading = false;
    notifyListeners();
    return false;
  }

  Future<void> loadMenus() async {
    if (_currentUser == null || _currentUser!.roleId <= 0) return;

    try {
      final response = await ApiService.post(
        ApiConstants.getMenusByRoleEndpoint,
        body: _currentUser!.roleId, // Expects integer role id
        requiresAuth: true,
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        _menus = data.map((e) => MenuWrapper.fromJson(e)).toList();
        notifyListeners();
      }
    } catch (_) {
      // Menu load error ignored or fallback kept
    }
  }

  static List<MobileScreen> _parseScreens(List data) =>
      data.map((e) => MobileScreen.fromJson(Map<String, dynamic>.from(e as Map))).toList()
        ..sort((a, b) => a.sort.compareTo(b.sort));

  /// Screens of the user's role (getMyMobileMenus), saved on the phone for the next start. Tried up to 3 times;
  /// when it still fails, the last saved screens stay (or none, with a retry on the home page).
  Future<void> loadMobileMenus() async {
    final user = _currentUser;
    if (user == null || _screensLoading) return;
    _screensLoading = true;
    notifyListeners();
    try {
      final supervisor = loadSupervisor();
      for (var attempt = 0; attempt < 3 && _currentUser == user; attempt++) {
        if (attempt > 0) await Future.delayed(Duration(seconds: 2 * attempt));
        try {
          final res = await ApiService.post(ApiConstants.myMobileMenusEndpoint, body: {});
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body);
            if (data is List) {
              if (_currentUser != user) return;
              _screens = _parseScreens(data);
              await StorageService.saveScreens(user.id, _screens!.map((s) => s.toJson()).toList());
              break;
            }
          }
          if (res.statusCode == 401 || res.statusCode == 403) break;
        } catch (_) {
          // offline or timed out: try again
        }
      }
      await supervisor;
    } finally {
      _screensLoading = false;
      notifyListeners();
    }
  }

  /// Asks the server whether the user is a staff supervisor. An older server without the endpoint keeps every screen.
  Future<void> loadSupervisor() async {
    try {
      final res = await ApiService.post(ApiConstants.amISupervisorEndpoint, body: {});
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        _supervisor = d is Map && d['supervisor'] == true;
        _attendanceManager = d is Map && (d['attendance'] == true || d['supervisor'] == true);
        notifyListeners();
      }
    } catch (_) {
      // offline: keep what we have
    }
  }

  Future<void> logout() async {
    UpdateService.reset(); // check for a newer app again after the next sign-in
    await SessionService.revoke(); // end the remembered session on the server too
    _remembered = false;
    _token = null;
    _currentUser = null;
    _screens = null;
    _supervisor = null;
    _attendanceManager = null;
    _menus = [];
    await StorageService.clearAuth();
    notifyListeners();
  }
}
