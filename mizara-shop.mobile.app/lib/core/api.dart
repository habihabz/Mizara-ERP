import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';

/// Thrown when the API answers 401 (not signed in / session ended).
class SignedOutException implements Exception {
  final String message;
  const SignedOutException([this.message = 'Please sign in']);
  @override
  String toString() => message;
}

class ApiException implements Exception {
  final String message;
  final int status;
  const ApiException(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

/// Lets debug builds reach a local API with a self-signed certificate.
class _DevHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..badCertificateCallback = (cert, host, port) =>
        host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2' || host.startsWith('192.168.');
}

/// HTTP client for the shop API.
///
/// The customer session is the same `mz_c` cookie the website uses (HttpOnly there).
/// Here it is captured from `Set-Cookie`, kept in the platform keystore and sent back
/// as `Cookie: mz_c=…` — it is never shown or logged.
class Api {
  static const _cookieName = 'mz_c';
  static const _storage = FlutterSecureStorage();
  static const _kCookie = 'mz_c_session';
  static const _kBaseUrl = 'shop_base_url';

  static String _baseUrl = AppConfig.defaultBaseUrl;
  static String? _session;

  /// Called when the server ends the session (401) so the account state can reset.
  static void Function()? onSignedOut;

  static String get baseUrl => _baseUrl;
  static bool get hasSession => (_session ?? '').isNotEmpty;

  static Future<void> init() async {
    if (kDebugMode && !kIsWeb) HttpOverrides.global = _DevHttpOverrides();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kBaseUrl);
    if (kDebugMode && saved != null && saved.trim().isNotEmpty) _baseUrl = saved.trim();
    try {
      _session = await _storage.read(key: _kCookie);
    } catch (_) {
      _session = null;
    }
  }

  static Future<void> setBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final u = url.trim().replaceAll(RegExp(r'/+$'), '');
    _baseUrl = u.isEmpty ? AppConfig.defaultBaseUrl : u;
    await prefs.setString(_kBaseUrl, _baseUrl);
    await clearSession();
  }

  static Future<void> clearSession() async {
    _session = null;
    try {
      await _storage.delete(key: _kCookie);
    } catch (_) {}
  }

  /// Full URL of a product / category photo.
  static String image(String? file) =>
      (file == null || file.isEmpty) ? '' : '$_baseUrl/api/Public/image/${Uri.encodeComponent(file)}';

  static Map<String, String> _headers({bool json = false}) => {
        'Accept': 'application/json',
        if (json) 'Content-Type': 'application/json',
        if (hasSession) 'Cookie': '$_cookieName=$_session',
      };

  static Future<void> _captureCookie(http.Response r) async {
    final raw = r.headers['set-cookie'];
    if (raw == null) return;
    final m = RegExp('(?:^|[;,]\\s*)$_cookieName=([^;,]*)').firstMatch(raw);
    if (m == null) return;
    final value = m.group(1) ?? '';
    final expired = value.isEmpty || RegExp(r'expires=Thu, 01 Jan 1970', caseSensitive: false).hasMatch(raw);
    if (expired) {
      await clearSession();
    } else {
      _session = value;
      try {
        await _storage.write(key: _kCookie, value: value);
      } catch (_) {}
    }
  }

  static Future<dynamic> _handle(http.Response r) async {
    await _captureCookie(r);
    if (r.statusCode == 401) {
      await clearSession();
      onSignedOut?.call();
      throw const SignedOutException();
    }
    dynamic body;
    try {
      body = r.body.isEmpty ? null : jsonDecode(r.body);
    } catch (_) {
      body = null;
    }
    if (r.statusCode == 429) throw const ApiException('Too many tries. Please wait a minute and try again.', 429);
    if (r.statusCode >= 400) {
      final msg = body is Map && body['message'] != null ? body['message'].toString() : 'Something went wrong (${r.statusCode})';
      throw ApiException(msg, r.statusCode);
    }
    return body;
  }

  static Uri _uri(String path, [Map<String, dynamic>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.toString().isNotEmpty) q[k] = v.toString();
    });
    return Uri.parse('$_baseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  static Future<dynamic> get(String path, [Map<String, dynamic>? query]) async {
    try {
      final r = await http.get(_uri(path, query), headers: _headers()).timeout(const Duration(seconds: 30));
      return _handle(r);
    } on SocketException {
      throw const ApiException('No internet connection. Please check and try again.');
    } on HandshakeException {
      throw const ApiException('Secure connection failed.');
    } on http.ClientException {
      throw const ApiException('Could not reach the shop. Please try again.');
    }
  }

  static Future<dynamic> post(String path, [Object? body]) async {
    try {
      final r = await http
          .post(_uri(path), headers: _headers(json: true), body: jsonEncode(body ?? {}))
          .timeout(const Duration(seconds: 40));
      return _handle(r);
    } on SocketException {
      throw const ApiException('No internet connection. Please check and try again.');
    } on HandshakeException {
      throw const ApiException('Secure connection failed.');
    } on http.ClientException {
      throw const ApiException('Could not reach the shop. Please try again.');
    }
  }

  /// Store-account / order endpoints answer `{ok:false, message}` with 200 for user errors.
  static Map<String, dynamic> ok(dynamic body) {
    if (body is Map && body['ok'] == false) throw ApiException((body['message'] ?? 'Something went wrong').toString());
    return body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
  }
}
