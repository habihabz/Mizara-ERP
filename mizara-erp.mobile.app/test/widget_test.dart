import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/core/services/api_service.dart';
import 'package:erp_mobile_app/core/utils/jwt_helper.dart';
import 'package:erp_mobile_app/models/user_model.dart';

void main() {
  group('Mizara ERP Unit Tests', () {
    test('User model deserialization', () {
      final user = User.fromJson({
        'usr_id': 101,
        'usr_name': 'Habeeb Rahman',
        'usr_username': 'habeeb',
        'usr_email': 'user@example.com',
        'usr_role_id': 1,
        'usr_role_name': 'Super Administrator',
      });

      expect(user.id, 101);
      expect(user.name, 'Habeeb Rahman');
      expect(user.username, 'habeeb');
      expect(user.roleId, 1);
    });

    test('JwtHelper correctly identifies expired and valid tokens', () {
      // Empty or null
      expect(JwtHelper.isTokenExpired(null), true);
      expect(JwtHelper.isTokenExpired(''), true);

      // Token expired in the past (exp: 1600000000 -> Sept 2020)
      // Base64Url for {"exp": 1600000000} is eyJleHAiOjE2MDAwMDAwMDB9
      const expiredToken = 'eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjE2MDAwMDAwMDB9.signature';
      expect(JwtHelper.isTokenExpired(expiredToken), true);

      // Token expiring far in future (exp: 2500000000 -> Mar 2049)
      // Base64Url for {"exp": 2500000000} is eyJleHAiOjI1MDAwMDAwMDB9
      const validToken = 'eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjI1MDAwMDAwMDB9.signature';
      expect(JwtHelper.isTokenExpired(validToken), false);

      final expiry = JwtHelper.getExpiryDate(validToken);
      expect(expiry != null, true);
      expect(expiry!.isAfter(DateTime.now()), true);
    });

    test('ApiService.notifySessionExpired triggers registered callback', () {
      String? caughtReason;
      ApiService.onSessionExpired = (reason) {
        caughtReason = reason;
      };

      ApiService.notifySessionExpired('Session timed out');
      expect(caughtReason, 'Session timed out');

      // Cleanup
      ApiService.onSessionExpired = null;
    });
  });
}
