import 'package:erp_mobile_app/screens/money/daily_cash_screen.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _r(String d, String s) => {'dc_date': '${d}T00:00:00', 'dc_status': s};

void main() {
  final night = DateTime(2027, 1, 2, 0, 20);
  test('after midnight the open evening stays on the page', () {
    expect(chooseCashDay(night, [_r('2027-01-01', 'Open')]), ('2027-01-01', '2027-01-01'));
    expect(chooseCashDay(DateTime(2027, 1, 2, 5, 59), [_r('2027-01-01', 'Open')]).$1, '2027-01-01');
  });
  test('today is shown once yesterday is closed or today is opened', () {
    expect(chooseCashDay(night, [_r('2027-01-01', 'Closed')]), ('2027-01-02', ''));
    expect(chooseCashDay(night, [_r('2027-01-01', 'Open'), _r('2027-01-02', 'Open')]), ('2027-01-02', '2027-01-01'));
    expect(chooseCashDay(night, []), ('2027-01-02', ''));
  });
  test('in the morning today is shown with a reminder of the open day', () {
    expect(chooseCashDay(DateTime(2027, 1, 2, 6), [_r('2027-01-01', 'Open')]), ('2027-01-02', '2027-01-01'));
  });
  test('an older day left open never takes the place of today', () {
    expect(chooseCashDay(night, [_r('2026-12-20', 'Open')]), ('2027-01-02', '2026-12-20'));
  });

  test('total in hand = start + sales - expenses + other, without the owner', () {
    Map<String, dynamic> pot(int id, String type, double bf, double bal) =>
        {'mp_id': id, 'mp_type': type, 'mp_bf': bf, 'mp_balance': bal, 'mp_opening_date': '2027-01-01T00:00:00'};
    Map<String, dynamic> mv(int p, int sort, String src, double i, double o) => {'mp_id': p, 'mv_sort': sort, 'mv_source_type': src, 'mv_in': i, 'mv_out': o};
    final pots = [pot(1, 'Cash', 3805, 3223), pot(4, 'Savings', 22274, 25274), pot(8, 'Bank', 54929.5, 34581.5), pot(5, 'Owner', 0, 999)];
    final rows = [
      mv(1, 0, 'DailyCash', 163, 0), mv(1, 1, 'DailyCash', 2370, 0), mv(8, 1, 'DailyCash', 6260, 0), mv(1, 3, 'DailyCash', 0, 3000),
      mv(4, 3, 'DailyCash', 3000, 0), mv(8, 5, 'Expense', 0, 20000), mv(1, 5, 'Expense', 0, 115), mv(8, 6, 'Purchase', 0, 108),
      mv(8, 8, 'Salary', 0, 6500), mv(5, 5, 'Expense', 0, 50),
    ];
    final h = handTotal('2027-01-01', pots, rows)!;
    expect([h.start, h.sales, h.expenses, h.other, h.cash, h.bank, h.total], [81008.5, 8630, 20115, -6445, 28497, 34581.5, 63078.5]);
    expect(handTotal('2026-12-31', pots, const []), isNull);
  });
}
