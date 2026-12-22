import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import '../../models/user_model.dart';

class StorageService {
  static const String _keyToken = 'auth_token';
  static const String _keyUser = 'auth_user';
  static const String _keyServerUrl = 'custom_server_url_v2';
  static const String _keySavedUsername = 'saved_username';

  static Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  static Future<void> saveToken(String token) async {
    final p = await _prefs;
    await p.setString(_keyToken, token);
  }

  static Future<String?> getToken() async {
    final p = await _prefs;
    return p.getString(_keyToken);
  }

  static Future<void> saveUser(User user) async {
    final p = await _prefs;
    await p.setString(_keyUser, jsonEncode(user.toJson()));
  }

  static Future<User?> getUser() async {
    final p = await _prefs;
    final data = p.getString(_keyUser);
    if (data == null || data.isEmpty) return null;
    try {
      return User.fromJson(jsonDecode(data));
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveServerUrl(String url) async {
    final p = await _prefs;
    await p.setString(_keyServerUrl, url.trim());
  }

  static Future<void> clearServerUrl() async {
    final p = await _prefs;
    await p.remove(_keyServerUrl);
    await p.remove('server_url');
  }

  static Future<String> getServerUrl() async {
    final p = await _prefs;
    final saved = p.getString(_keyServerUrl);
    if (saved != null && saved.trim().isNotEmpty) {
      // The old placeholder default never pointed at a real server.
      if (saved.contains('YOUR-MIZARA-API')) {
        await p.remove(_keyServerUrl);
        return defaultServerUrl;
      }
      return saved.trim();
    }
    return defaultServerUrl;
  }

  /// The browser version served by an ERP server (e.g. https://erp.mizarafancy.com/m/) talks to that same server;
  /// the phone apps and a local `flutter run` use production.
  static String get defaultServerUrl {
    if (kIsWeb) {
      final host = Uri.base.host;
      if (host.isNotEmpty && host != 'localhost' && host != '127.0.0.1') return Uri.base.origin;
    }
    return ApiConstants.defaultProductionUrl;
  }

  static Future<void> saveUsername(String username) async {
    final p = await _prefs;
    await p.setString(_keySavedUsername, username);
  }

  static Future<String?> getSavedUsername() async {
    final p = await _prefs;
    return p.getString(_keySavedUsername);
  }

  // ─── "Remember me" refresh token: platform keystore, never shared_preferences ───
  static const _secure = FlutterSecureStorage();
  static const String _keyRefresh = 'auth_refresh_token';

  static Future<void> saveRefreshToken(String? token) async {
    try {
      if (token == null || token.isEmpty) {
        await _secure.delete(key: _keyRefresh);
      } else {
        await _secure.write(key: _keyRefresh, value: token);
      }
    } catch (_) {
      // keystore unavailable: the session simply won't be remembered
    }
  }

  static Future<String?> getRefreshToken() async {
    try {
      final t = await _secure.read(key: _keyRefresh);
      return (t == null || t.isEmpty) ? null : t;
    } catch (_) {
      return null;
    }
  }

  /// The signed-in user's allocated app screens (getMyMobileMenus), so the app opens with the right screens
  /// before the server answers, and offline. Kept per user id; removed on sign-out.
  static const String _keyScreens = 'auth_mobile_screens';

  static Future<void> saveScreens(int userId, List<Map<String, dynamic>> screens) async {
    final p = await _prefs;
    await p.setString(_keyScreens, jsonEncode({'user': userId, 'screens': screens}));
  }

  static Future<List<Map<String, dynamic>>?> getScreens(int userId) async {
    final p = await _prefs;
    final data = p.getString(_keyScreens);
    if (data == null || data.isEmpty) return null;
    try {
      final j = jsonDecode(data);
      if (j is! Map || j['user'] != userId || j['screens'] is! List) return null;
      return (j['screens'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearAuth() async {
    final p = await _prefs;
    await p.remove(_keyToken);
    await p.remove(_keyUser);
    await p.remove(_keyScreens);
    await saveRefreshToken(null);
  }
}
