import 'dart:convert';

/// Helper to decode JWT payloads and inspect expiration without third-party dependencies.
class JwtHelper {
  /// Checks whether a JWT token is expired.
  /// If [buffer] is supplied, treats tokens expiring within [buffer] as expired.
  static bool isTokenExpired(
    String? token, {
    Duration buffer = const Duration(seconds: 10),
  }) {
    if (token == null || token.trim().isEmpty) return true;

    final parts = token.trim().split('.');
    if (parts.length != 3) {
      // Non-JWT token string - let server validate
      return false;
    }

    try {
      final payload = _decodeBase64Url(parts[1]);
      final map = jsonDecode(payload);
      if (map is Map && map.containsKey('exp')) {
        final exp = map['exp'];
        if (exp is num) {
          final expiryDate =
              DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
          final checkDate = DateTime.now().toUtc().add(buffer);
          return checkDate.isAfter(expiryDate);
        }
      }
    } catch (_) {
      return false;
    }

    return false;
  }

  /// Extracts the expiration DateTime (UTC) from the JWT token, if present.
  static DateTime? getExpiryDate(String? token) {
    if (token == null || token.trim().isEmpty) return null;

    final parts = token.trim().split('.');
    if (parts.length != 3) return null;

    try {
      final payload = _decodeBase64Url(parts[1]);
      final map = jsonDecode(payload);
      if (map is Map && map.containsKey('exp')) {
        final exp = map['exp'];
        if (exp is num) {
          return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static String _decodeBase64Url(String input) {
    var output = input.replaceAll('-', '+').replaceAll('_', '/');
    switch (output.length % 4) {
      case 0:
        break;
      case 2:
        output += '==';
        break;
      case 3:
        output += '=';
        break;
      default:
        throw Exception('Illegal base64url string!');
    }
    return utf8.decode(base64Url.decode(base64.normalize(output)));
  }
}
