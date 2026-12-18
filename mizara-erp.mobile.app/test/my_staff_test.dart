import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/models/my_staff.dart';
import 'package:erp_mobile_app/models/mobile_menu.dart';

void main() {
  test('MyStaffHome reads profile, pay, last payout and lists', () {
    final h = MyStaffHome.fromJson({
      'profile': {
        'linked_yn': 'Y', 'e_code': 'TS1', 'e_name': 'Asha', 'e_pay_type': 'Daily', 'rate': 800, 'today': '2026-12-18',
        'supervisor_yn': 'N', 'shop_location_yn': 'Y', 'today_id': 4, 'today_start': '08:00', 'today_end': null, 'today_method': 'GPS',
      },
      'pay': {'days': 2, 'hours': 18.5, 'open_days': 0, 'gross': 1600, 'advances': 500, 'purchases': 350, 'net': 750, 'release_id': null},
      'lastPayout': {'sr_id': 7, 'month': '2026-11', 'net': 21000, 'gross': 22000, 'paid_mode': 'Cash', 'paid_date': '2026-12-01'},
      'attendance': [
        {'a_date': '2026-12-18', 'a_start_time': '08:00', 'a_end_time': null, 'a_hours': null, 'a_start_method': 'GPS'},
      ],
      'advances': [{'sa_date': '2026-12-05', 'sa_amount': 500, 'sa_payment_mode': 'Cash', 'sa_remarks': ''}],
      'purchases': [{'stp_date': '2026-12-06', 'stp_amount': 350, 'stp_bill_no': 'B12', 'stp_bill_id': 99}],
      'payslips': [{'sr_id': 7, 'month': '2026-11', 'month_name': 'November 2026', 'net': 21000}],
    });
    expect(h.linked, isTrue);
    expect(h.startedToday, isTrue);
    expect(h.finishedToday, isFalse);
    expect(h.pay!.released, isFalse);
    expect(h.pay!.net, 750);
    expect(h.lastPayout!.id, 7);
    expect(h.attendance.single.end, '');
    expect(h.advances.single.note, 'Cash');
    expect(h.purchases.single.billId, 99);
    expect(h.payslips.single.monthName, 'November 2026');
  });

  test('Unlinked login gives an empty page', () {
    final h = MyStaffHome.fromJson({'profile': {'linked_yn': 'N'}, 'attendance': [], 'payslips': []});
    expect(h.linked, isFalse);
    expect(h.pay, isNull);
    expect(h.startedToday, isFalse);
  });

  test('Payslip detail reads the slip header and lines', () {
    final d = PayslipDetail.fromJson({
      'slip': {'sr_id': 3, 'sr_month': '2026-11', 'sr_month_name': 'November 2026', 'e_name': 'Asha', 'sr_pay_type': 'Hourly',
        'sr_rate': 50, 'sr_hours': 160, 'sr_gross': 8000, 'sr_advances': 1000, 'sr_purchases': 0, 'sr_net': 7000, 'sr_paid_mode': 'Bank'},
      'advances': [{'date': '2026-11-10', 'amount': 1000, 'mode': 'Cash', 'remarks': 'rent'}],
      'purchases': [],
    })!;
    expect(d.slip.net, 7000);
    expect(d.slip.hours, 160);
    expect(d.advances.single.note, 'Cash · rent');
    expect(PayslipDetail.fromJson({'slip': null}), isNull);
  });

  test('Supervisor-only screens are listed', () {
    expect(MobileScreen.supervisorKeys, containsAll(['attendance', 'staff_salary']));
    expect(MobileScreen.allKeys.first, 'my_attendance');
  });
}
