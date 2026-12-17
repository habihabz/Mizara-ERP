import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/providers/expense_provider.dart';

void main() {
  test('expense period ranges', () {
    final now = DateTime(2026, 3, 15, 10);
    expect(ExpenseProvider.rangeFor(ExpensePeriod.today, now), (DateTime(2026, 3, 15), DateTime(2026, 3, 15)));
    expect(ExpenseProvider.rangeFor(ExpensePeriod.last7, now), (DateTime(2026, 3, 9), DateTime(2026, 3, 15)));
    expect(ExpenseProvider.rangeFor(ExpensePeriod.thisMonth, now), (DateTime(2026, 3, 1), DateTime(2026, 3, 15)));
    expect(ExpenseProvider.rangeFor(ExpensePeriod.lastMonth, now), (DateTime(2026, 2, 1), DateTime(2026, 2, 28)));
  });

  test('bank account only sent for bank expenses; purchase rows are read-only', () {
    final e = ExpenseEntry(shopId: 1, category: 2, description: ' Tea ', amount: 50, account: 7);
    final j = e.toJson(9);
    expect(j['ex_account'], isNull);
    expect(j['ex_description'], 'Tea');
    expect(j['ex_upd_by'], 9);
    expect(j['ex_date'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    e.mode = 'Bank';
    expect(e.toJson(9)['ex_account'], 7);
    expect(ExpenseEntry.fromJson({'ex_id': 3, 'ex_payment_mode': 'Purchase', 'ex_purchase_advance': 12}).isPurchase, isTrue);
  });
}
