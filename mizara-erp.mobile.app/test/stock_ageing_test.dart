import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/screens/stock/stock_ageing_screen.dart';

void main() {
  test('ageing params: all stock, any age sends nothing', () {
    expect(const AgeingQuery().params, isEmpty);
  });

  test('ageing params: dates and ageing days', () {
    final q = AgeingQuery(
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 22),
      age: const AgeDays('31–60 days', 31, 60),
    );
    expect(q.params, {'from': '2026-12-01', 'to': '2026-12-22', 'minAge': 31, 'maxAge': 60});
    expect(const AgeingQuery(age: AgeDays('Over 90 days', 91)).params, {'minAge': 91});
    expect(const AgeingQuery(age: AgeDays('0–30 days', 0, 30)).params, {'maxAge': 30});
  });

  test('filter by category and search, oldest first', () {
    final rows = [
      {'item': 'Stud earring', 'code': 'A1', 'category': 'Jewellery', 'max_age': 40},
      {'item': 'Red lipstick', 'code': 'B1', 'category': 'Cosmetics', 'max_age': 200},
      {'item': 'Hoop earring', 'code': 'A2', 'category': 'Jewellery', 'max_age': 90},
      {'item': 'Loose pin', 'code': 'C1', 'category': null, 'max_age': 10},
    ];
    expect(AgeingQuery.filter(rows, '', '').map((r) => r['code']), ['B1', 'A2', 'A1', 'C1']);
    expect(AgeingQuery.filter(rows, 'Jewellery', '').map((r) => r['code']), ['A2', 'A1']);
    expect(AgeingQuery.filter(rows, 'Other', '').map((r) => r['code']), ['C1']);
    expect(AgeingQuery.filter(rows, '', 'stud').map((r) => r['code']), ['A1']);
  });
}
