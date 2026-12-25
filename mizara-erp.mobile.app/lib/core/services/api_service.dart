import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'storage_service.dart';
import 'navigation_service.dart';
import 'session_service.dart';
import '../constants/api_constants.dart';

/// Allows self-signed certificates during local development
class DevHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (X509Certificate cert, String host, int port) {
        // Allow self-signed certificates for localhost, 127.0.0.1, or 10.0.2.2
        return host == 'localhost' ||
            host == '127.0.0.1' ||
            host == '10.0.2.2' ||
            host.startsWith('192.168.');
      };
  }
}

class SessionExpiredException implements Exception {
  final String message;
  const SessionExpiredException([this.message = 'Session has expired.']);

  @override
  String toString() => 'SessionExpiredException: $message';
}

class ApiService {
  /// Global callback invoked whenever an authenticated request detects an expired or timed-out session.
  static void Function(String reason)? onSessionExpired;

  static void setupSecurityOverrides() {
    if (!kIsWeb) {
      HttpOverrides.global = DevHttpOverrides();
    }
  }

  static void notifySessionExpired([
    String reason = 'Your session has timed out. Please sign in again.',
  ]) {
    if (onSessionExpired != null) {
      onSessionExpired!(reason);
    } else {
      StorageService.clearAuth();
      NavigationService.navigateToLogin(reason: reason);
    }
  }

  static Future<Map<String, String>> _getHeaders({bool requiresAuth = true}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ApiConstants.mobileApiKeyHeader: ApiConstants.mobileApiKey,
    };


    if (requiresAuth) {
      // renews a remembered session first if the JWT is about to expire (throws when offline)
      final token = await SessionService.validToken();
      if (token == null) {
        notifySessionExpired('Your session has expired. Please sign in again.');
      } else {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  /// Sends a request; on 401 renews the remembered session once and retries, else signs out.
  static Future<http.Response> _send(
    Future<http.Response> Function(Map<String, String> headers) send, {
    required bool requiresAuth,
    bool json = true,
  }) async {
    var headers = await _getHeaders(requiresAuth: requiresAuth);
    if (!json) headers.remove('Content-Type');
    var response = await send(headers);

    if (requiresAuth && response.statusCode == 401) {
      final renewed = await SessionService.renew();
      if (renewed != null) {
        headers = Map.of(headers)..['Authorization'] = 'Bearer $renewed';
        response = await send(headers);
      }
      if (response.statusCode == 401) {
        notifySessionExpired('Your session has timed out. Please sign in again.');
      }
    }
    return response;
  }

  static Future<http.Response> post(
    String endpoint, {
    dynamic body,
    bool requiresAuth = true,
  }) async {
    final baseUrl = await StorageService.getServerUrl();
    final uri = Uri.parse('$baseUrl$endpoint');
    final encoded = body != null ? jsonEncode(body) : null;
    return _send(
      (h) => http.post(uri, headers: h, body: encoded).timeout(const Duration(seconds: 30)),
      requiresAuth: requiresAuth,
    );
  }

  /// Multipart upload of one file (form field [field]). Content-Type is set by the request itself.
  static Future<http.Response> uploadFile(
    String endpoint, {
    required List<int> bytes,
    required String filename,
    String field = 'file',
  }) async {
    final baseUrl = await StorageService.getServerUrl();
    final uri = Uri.parse('$baseUrl$endpoint');
    return _send(
      (h) async {
        final request = http.MultipartRequest('POST', uri)
          ..headers.addAll(h)
          ..files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename));
        final streamed = await request.send().timeout(const Duration(seconds: 90));
        return http.Response.fromStream(streamed);
      },
      requiresAuth: true,
      json: false,
    );
  }

  /// Multipart upload of several files (all in form field [field]) with text [fields].
  static Future<http.Response> uploadFiles(
    String endpoint, {
    required List<({List<int> bytes, String filename})> files,
    Map<String, String> fields = const {},
    String field = 'files',
  }) async {
    final baseUrl = await StorageService.getServerUrl();
    final uri = Uri.parse('$baseUrl$endpoint');
    return _send(
      (h) async {
        final request = http.MultipartRequest('POST', uri)
          ..headers.addAll(h)
          ..fields.addAll(fields);
        for (final f in files) {
          request.files.add(http.MultipartFile.fromBytes(field, f.bytes, filename: f.filename));
        }
        final streamed = await request.send().timeout(const Duration(seconds: 120));
        return http.Response.fromStream(streamed);
      },
      requiresAuth: true,
      json: false,
    );
  }

  static Future<http.Response> get(
    String endpoint, {
    bool requiresAuth = true,
  }) async {
    final baseUrl = await StorageService.getServerUrl();
    final uri = Uri.parse('$baseUrl$endpoint');
    return _send(
      (h) => http.get(uri, headers: h).timeout(const Duration(seconds: 30)),
      requiresAuth: requiresAuth,
    );
  }
}
