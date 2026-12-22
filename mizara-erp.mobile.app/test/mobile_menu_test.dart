import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/models/mobile_menu.dart';

void main() {
  test('mobile screen from the API', () {
    final s = MobileScreen.fromJson({'mm_key': 'cash_bank', 'mm_name': 'Cash & Bank', 'sort': 20, 'home_yn': 'N'});
    expect(s.key, 'cash_bank');
    expect(s.sort, 20);
    expect(s.home, isFalse);
    expect(MobileScreen.fromJson({'mm_key': 'items', 'sort': '10'}).home, isTrue);
  });

  test('saved screen reads back the same', () {
    const s = MobileScreen('reorder', 'Reorder', sort: 20, home: false);
    final r = MobileScreen.fromJson(s.toJson());
    expect([r.key, r.name, r.sort, r.home], ['reorder', 'Reorder', 20, false]);
  });

  test('app knows every seeded screen key', () {
    expect(MobileScreen.allKeys, containsAll(['cash_bank', 'reorder', 'attendance', 'staff_salary', 'shop_sales', 'items',
      'new_purchase', 'purchases', 'add_expense', 'expenses', 'online_orders', 'ai_assistant', 'all_menus']));
  });
}
