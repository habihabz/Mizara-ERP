import 'dart:convert';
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
      return saved.trim();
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

  static Future<void> clearAuth() async {
    final p = await _prefs;
    await p.remove(_keyToken);
    await p.remove(_keyUser);
  }
}
