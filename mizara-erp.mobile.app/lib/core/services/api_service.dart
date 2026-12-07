import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'storage_service.dart';
import 'navigation_service.dart';
import '../utils/jwt_helper.dart';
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
      final token = await StorageService.getToken();
      if (token == null || token.isEmpty) {
        notifySessionExpired('Authentication required. Please sign in.');
      } else if (JwtHelper.isTokenExpired(token)) {
        notifySessionExpired('Your session has expired. Please sign in again.');
      } else {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  static Future<http.Response> post(
    String endpoint, {
    dynamic body,
    bool requiresAuth = true,
  }) async {
    final baseUrl = await StorageService.getServerUrl();
    final uri = Uri.parse('$baseUrl$endpoint');
    final headers = await _getHeaders(requiresAuth: requiresAuth);

    final response = await http
        .post(
          uri,
          headers: headers,
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(const Duration(seconds: 30));

    if (requiresAuth && response.statusCode == 401) {
      notifySessionExpired('Your session has timed out. Please sign in again.');
    }

    return response;
  }

  static Future<http.Response> get(
    String endpoint, {
    bool requiresAuth = true,
  }) async {
    final baseUrl = await StorageService.getServerUrl();
    final uri = Uri.parse('$baseUrl$endpoint');
    final headers = await _getHeaders(requiresAuth: requiresAuth);

    final response = await http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 30));

    if (requiresAuth && response.statusCode == 401) {
      notifySessionExpired('Your session has timed out. Please sign in again.');
    }

    return response;
  }
}
