import 'package:erp_mobile_app/core/services/contact_saver.dart';
import 'package:erp_mobile_app/screens/customers/qbizo_customers_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QbizoCustomer.toWhatsApp (same rule as the web page)', () {
    test('10 digits get 91', () => expect(QbizoCustomer.toWhatsApp('95620 98483'), '919562098483'));
    test('leading 0 is replaced', () => expect(QbizoCustomer.toWhatsApp('09562098483'), '919562098483'));
    test('+91 kept', () => expect(QbizoCustomer.toWhatsApp('+91 95620-98483'), '919562098483'));
    test('foreign number kept', () => expect(QbizoCustomer.toWhatsApp('+971 50 123 4567'), '971501234567'));
    test('short or empty is unusable', () {
      expect(QbizoCustomer.toWhatsApp('12345'), isNull);
      expect(QbizoCustomer.toWhatsApp(''), isNull);
    });
  });

  group('ContactSaver.key matches the same number written differently', () {
    test('+91, 0 and plain are equal', () {
      expect(ContactSaver.key('+91 95620 98483'), '9562098483');
      expect(ContactSaver.key('09562098483'), '9562098483');
      expect(ContactSaver.key('9562098483'), '9562098483');
    });
    test('short numbers stay as they are', () => expect(ContactSaver.key('12345'), '12345'));
  });
}
