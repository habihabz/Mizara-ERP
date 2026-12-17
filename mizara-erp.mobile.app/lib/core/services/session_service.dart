import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../models/user_model.dart';
import '../constants/api_constants.dart';
import '../utils/jwt_helper.dart';
import 'storage_service.dart';

/// Thrown when the token needs renewing but the server cannot be reached.
/// The session is kept, so the user is not signed out for being offline.
class SessionOfflineException implements Exception {
  @override
  String toString() => 'Could not reach the server. Check your connection and try again.';
}

/// "Remember me": keeps the staff user signed in by swapping the refresh token
/// (POST /api/Login/refreshToken) for a new 8-hour JWT + a new refresh token before the JWT runs out.
/// The server rotates the refresh token on every use and ends the session if an old one is replayed,
/// the user is deactivated or the password changes.
class SessionService {
  /// Renew this long before the JWT expires.
  static const Duration renewBefore = Duration(minutes: 5);

  /// Told about every renewed session so the UI state (AuthProvider) stays in step.
  static void Function(String token, User user)? onRenewed;

  static Completer<String?>? _inFlight;

  static String get deviceLabel {
    if (kIsWeb) return 'Web';
    return Platform.operatingSystem[0].toUpperCase() + Platform.operatingSystem.substring(1);
  }

  /// A JWT that is good for at least [renewBefore], renewing it if needed.
  /// Returns null when the user must sign in again; throws [SessionOfflineException] when offline.
  static Future<String?> validToken() async {
    final token = await StorageService.getToken();
    if (token != null && token.isNotEmpty && !JwtHelper.isTokenExpired(token, buffer: renewBefore)) {
      return token;
    }
    final renewed = await renew();
    if (renewed != null) return renewed;
    // nothing to renew with: a token that is still (briefly) valid is better than none
    return (token != null && !JwtHelper.isTokenExpired(token)) ? token : null;
  }

  /// Swaps the stored refresh token now. Only one renewal runs at a time; parallel callers share it.
  /// Returns the new JWT, or null when there is no remembered session or the server refused it.
  static Future<String?> renew() {
    if (_inFlight != null) return _inFlight!.future;
    final c = Completer<String?>();
    _inFlight = c;
    _doRenew().then(c.complete, onError: c.completeError).whenComplete(() => _inFlight = null);
    return c.future;
  }

  static Future<String?> _doRenew() async {
    final refresh = await StorageService.getRefreshToken();
    if (refresh == null) return null;

    final baseUrl = await StorageService.getServerUrl();
    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$baseUrl${ApiConstants.refreshTokenEndpoint}'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              ApiConstants.mobileApiKeyHeader: ApiConstants.mobileApiKey,
            },
            body: jsonEncode({'refreshToken': refresh, 'device': deviceLabel}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw SessionOfflineException();
    }

    if (res.statusCode == 401 || res.statusCode == 400) {
      await StorageService.saveRefreshToken(null); // refused for good: sign in again
      return null;
    }
    if (res.statusCode != 200) throw SessionOfflineException(); // 5xx / 429: try again later

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final token = data['token']?.toString() ?? '';
    final next = data['refreshToken']?.toString() ?? '';
    if (token.isEmpty || next.isEmpty || data['user'] == null) {
      await StorageService.saveRefreshToken(null);
      return null;
    }
    final user = User.fromJson(data['user']);
    // store the new refresh token first: the old one is already dead on the server
    await StorageService.saveRefreshToken(next);
    await StorageService.saveToken(token);
    await StorageService.saveUser(user);
    onRenewed?.call(token, user);
    return token;
  }

  /// Sign out on the server too (best effort; works without a valid JWT).
  static Future<void> revoke() async {
    final refresh = await StorageService.getRefreshToken();
    if (refresh == null) return;
    try {
      final baseUrl = await StorageService.getServerUrl();
      await http
          .post(
            Uri.parse('$baseUrl${ApiConstants.logoutEndpoint}'),
            headers: {
              'Content-Type': 'application/json',
              ApiConstants.mobileApiKeyHeader: ApiConstants.mobileApiKey,
            },
            body: jsonEncode({'refreshToken': refresh}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // offline: the session still expires on its own
    }
  }
}
