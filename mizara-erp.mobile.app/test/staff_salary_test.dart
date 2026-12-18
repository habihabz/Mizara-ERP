import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/providers/staff_provider.dart';

void main() {
  test('hours between start and end', () {
    expect(AttendanceEntry.hoursBetween(const TimeOfDay(hour: 9, minute: 0), const TimeOfDay(hour: 17, minute: 30)), 8.5);
    expect(AttendanceEntry.hoursBetween(const TimeOfDay(hour: 9, minute: 0), null), 0);
    expect(AttendanceEntry.hoursBetween(const TimeOfDay(hour: 18, minute: 0), const TimeOfDay(hour: 9, minute: 0)), 0);
  });

  test('time parse and format round trip', () {
    final t = AttendanceEntry.parseTime('09:05');
    expect(t, const TimeOfDay(hour: 9, minute: 5));
    expect(AttendanceEntry.fmtTime(t), '09:05');
    expect(AttendanceEntry.parseTime(null), isNull);
  });

  test('gross pay by pay type (same rule as getSalarySheet)', () {
    expect(StaffProvider.grossPay('Fixed', 15000, 3, 20), 15000);
    expect(StaffProvider.grossPay('Daily', 800, 22, 0), 17600);
    expect(StaffProvider.grossPay('Hourly', 100, 0, 7.5), 750);
  });

  test('day pay of an attendance entry', () {
    final d = AttendanceEntry(payType: 'Daily', rate: 800, start: const TimeOfDay(hour: 10, minute: 0));
    expect(d.pay, 800);
    final h = AttendanceEntry(payType: 'Hourly', rate: 100, start: const TimeOfDay(hour: 10, minute: 0), end: const TimeOfDay(hour: 14, minute: 30));
    expect(h.pay, 450);
    expect(AttendanceEntry(payType: 'Fixed', rate: 15000).pay, 0);
  });

  test('salary row from the API and net', () {
    final r = SalaryRow.fromJson({
      'ss_employee': 4, 'ss_employee_name': 'Daily Test', 'ss_pay_type': 'Daily', 'ss_rate': '800.00', 'ss_days': 2,
      'ss_gross': 1600, 'ss_advances': 500, 'ss_purchases': 350, 'ss_net': 750, 'ss_month': '2026-12',
    });
    expect(r.deductions, 850);
    expect(r.net, 750);
  });

  test('staff purchase json drops the bill id without a bill number', () {
    final p = StaffPurchaseEntry(employee: 1, date: DateTime(2026, 12, 6), billNo: '  ', billId: 99, amount: 350);
    final j = p.toJson(7);
    expect(j['stp_bill_no'], isNull);
    expect(j['stp_bill_id'], isNull);
    expect(j['stp_month'], '2026-12-01');
    expect(j['stp_cre_by'], 7);
  });

  test('advance sends the account only for bank', () {
    final a = AdvanceEntry(employee: 1, amount: 500, mode: 'Cash', account: 3, month: DateTime(2026, 11, 20));
    expect(a.toJson(1)['sa_account'], isNull);
    expect(a.toJson(1)['sa_month'], '2026-11-01');
    a.mode = 'Bank';
    expect(a.toJson(1)['sa_account'], 3);
  });
}
