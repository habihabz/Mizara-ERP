import '../core/utils/format.dart';

/// "My Attendance & Pay" (dbo.getMyStaffHome): the signed-in staff member's own data only.
class MyStaffHome {
  final bool linked; // login is linked to a staff record (Employees.e_user)
  final String code;
  final String name;
  final String designation;
  final String shop;
  final String payType;
  final double rate;
  final String today; // yyyy-MM-dd (India time, server clock)
  final bool supervisor;
  final bool shopLocationSet;
  final int? todayId;
  final String todayStart; // HH:mm or ''
  final String todayEnd;
  final double todayHours;
  final String todayMethod;
  final MyPay? pay;
  final Payslip? lastPayout;
  final List<MyDay> attendance;
  final List<MyMoney> advances;
  final List<MyMoney> purchases;
  final List<MyMoney> additions; // incentives & bonus of the month (note = type · remarks)
  final List<Payslip> payslips;
  final List<SalaryMonth> salaryMonths; // every month's salary, newest first (empty from an older server)
  final List<MyShop> shops; // shops I may start at (home first)
  final String todayShop;

  const MyStaffHome({
    this.linked = false,
    this.code = '',
    this.name = '',
    this.designation = '',
    this.shop = '',
    this.payType = 'Fixed',
    this.rate = 0,
    this.today = '',
    this.supervisor = false,
    this.shopLocationSet = false,
    this.todayId,
    this.todayStart = '',
    this.todayEnd = '',
    this.todayHours = 0,
    this.todayMethod = '',
    this.pay,
    this.lastPayout,
    this.attendance = const [],
    this.advances = const [],
    this.purchases = const [],
    this.additions = const [],
    this.payslips = const [],
    this.salaryMonths = const [],
    this.shops = const [],
    this.todayShop = '',
  });

  /// Any of my shops has a check-in area (GPS pin or Wi-Fi IP).
  bool get canStartSomewhere => shops.isEmpty ? shopLocationSet : shops.any((s) => s.locationSet);

  bool get startedToday => todayStart.isNotEmpty;
  bool get finishedToday => todayEnd.isNotEmpty;

  static List<Map<String, dynamic>> _rows(dynamic v) =>
      v is List ? v.map((e) => Map<String, dynamic>.from(e as Map)).toList() : const [];

  factory MyStaffHome.fromJson(Map<String, dynamic> j) {
    final p = j['profile'] is Map ? Map<String, dynamic>.from(j['profile'] as Map) : <String, dynamic>{};
    final pay = j['pay'] is Map ? Map<String, dynamic>.from(j['pay'] as Map) : null;
    final last = j['lastPayout'] is Map ? Map<String, dynamic>.from(j['lastPayout'] as Map) : null;
    final todayId = Fmt.toInt(p['today_id']);
    return MyStaffHome(
      linked: p['linked_yn'] == 'Y',
      code: Fmt.str(p['e_code']),
      name: Fmt.str(p['e_name']),
      designation: Fmt.str(p['designation']),
      shop: Fmt.str(p['shop_name']),
      payType: Fmt.str(p['e_pay_type']).isEmpty ? 'Fixed' : Fmt.str(p['e_pay_type']),
      rate: Fmt.toDouble(p['rate']),
      today: Fmt.str(p['today']),
      supervisor: p['supervisor_yn'] == 'Y',
      shopLocationSet: p['shop_location_yn'] == 'Y',
      todayId: todayId > 0 ? todayId : null,
      todayStart: Fmt.str(p['today_start']).trim(),
      todayEnd: Fmt.str(p['today_end']).trim(),
      todayHours: Fmt.toDouble(p['today_hours']),
      todayMethod: Fmt.str(p['today_method']),
      pay: pay == null ? null : MyPay.fromJson(pay),
      lastPayout: last == null ? null : Payslip.fromJson(last),
      attendance: _rows(j['attendance']).map(MyDay.fromJson).toList(),
      advances: _rows(j['advances']).map(MyMoney.advance).toList(),
      purchases: _rows(j['purchases']).map(MyMoney.purchase).toList(),
      additions: _rows(j['additions']).map(MyMoney.addition).toList(),
      payslips: _rows(j['payslips']).map(Payslip.fromJson).toList(),
      salaryMonths: _rows(j['salaryMonths']).map(SalaryMonth.fromJson).toList(),
      shops: _rows(j['shops']).map(MyShop.fromJson).toList(),
      todayShop: Fmt.str(p['today_shop_name']),
    );
  }
}

/// One month in "My salary slips": frozen payslip figures when released (status Paid), else the pay worked out so far
/// (status In progress for this month, Not released for older months).
class SalaryMonth {
  final String month; // yyyy-MM
  final String monthName;
  final String payType;
  final double rate;
  final int days;
  final double hours;
  final int openDays;
  final double gross;
  final double advances;
  final double purchases;
  final double incentives;
  final double bonus;
  final double net;
  final int? releaseId;
  final String paidDate;
  final String paidMode;
  final String status; // Paid / In progress / Not released
  const SalaryMonth({required this.month, this.monthName = '', this.payType = '', this.rate = 0, this.days = 0, this.hours = 0,
      this.openDays = 0, this.gross = 0, this.advances = 0, this.purchases = 0, this.incentives = 0, this.bonus = 0, this.net = 0, this.releaseId, this.paidDate = '',
      this.paidMode = '', this.status = ''});

  bool get paid => releaseId != null;
  DateTime get start => DateTime.tryParse('$month-01') ?? DateTime.now();

  factory SalaryMonth.fromJson(Map<String, dynamic> j) {
    final rid = Fmt.toInt(j['release_id']);
    return SalaryMonth(
      month: Fmt.str(j['month']),
      monthName: Fmt.str(j['month_name']),
      payType: Fmt.str(j['pay_type']),
      rate: Fmt.toDouble(j['rate']),
      days: Fmt.toInt(j['days']),
      hours: Fmt.toDouble(j['hours']),
      openDays: Fmt.toInt(j['open_days']),
      gross: Fmt.toDouble(j['gross']),
      advances: Fmt.toDouble(j['advances']),
      purchases: Fmt.toDouble(j['purchases']),
      incentives: Fmt.toDouble(j['incentives']),
      bonus: Fmt.toDouble(j['bonus']),
      net: Fmt.toDouble(j['net']),
      releaseId: rid > 0 ? rid : null,
      paidDate: Fmt.str(j['paid_date']),
      paidMode: Fmt.str(j['paid_mode']),
      status: Fmt.str(j['status']),
    );
  }
}

/// The month's pay so far (or the frozen payslip figures once released).
class MyPay {
  final int days;
  final double hours;
  final int openDays;
  final double gross;
  final double advances;
  final double purchases;
  final double incentives;
  final double bonus;
  final double net;
  final int? releaseId;
  final String paidDate;
  const MyPay({this.days = 0, this.hours = 0, this.openDays = 0, this.gross = 0, this.advances = 0, this.purchases = 0,
      this.incentives = 0, this.bonus = 0, this.net = 0, this.releaseId, this.paidDate = ''});

  bool get released => releaseId != null;

  factory MyPay.fromJson(Map<String, dynamic> j) {
    final rid = Fmt.toInt(j['release_id']);
    return MyPay(
      days: Fmt.toInt(j['days']),
      hours: Fmt.toDouble(j['hours']),
      openDays: Fmt.toInt(j['open_days']),
      gross: Fmt.toDouble(j['gross']),
      advances: Fmt.toDouble(j['advances']),
      purchases: Fmt.toDouble(j['purchases']),
      incentives: Fmt.toDouble(j['incentives']),
      bonus: Fmt.toDouble(j['bonus']),
      net: Fmt.toDouble(j['net']),
      releaseId: rid > 0 ? rid : null,
      paidDate: Fmt.str(j['paid_date']),
    );
  }
}

class MyDay {
  final String date; // yyyy-MM-dd
  final String start;
  final String end;
  final double hours;
  final String method; // Supervisor / GPS / Wi-Fi
  final String remarks;
  final String shop;
  final bool corrected;
  final String origStart;
  final String origEnd;
  const MyDay(this.date, this.start, this.end, this.hours, this.method, this.remarks,
      {this.shop = '', this.corrected = false, this.origStart = '', this.origEnd = ''});

  factory MyDay.fromJson(Map<String, dynamic> j) => MyDay(
        Fmt.str(j['a_date']),
        Fmt.str(j['a_start_time']).trim(),
        Fmt.str(j['a_end_time']).trim(),
        Fmt.toDouble(j['a_hours']),
        Fmt.str(j['a_start_method']),
        Fmt.str(j['a_remarks']),
        shop: Fmt.str(j['a_shop_name']),
        corrected: j['a_corrected_yn'] == 'Y',
        origStart: Fmt.str(j['a_orig_start']).trim(),
        origEnd: Fmt.str(j['a_orig_end']).trim(),
      );
}

/// An advance or a staff purchase (bill number for purchases).
class MyMoney {
  final String date;
  final double amount;
  final String note;
  final String billNo;
  final int? billId;
  const MyMoney(this.date, this.amount, this.note, {this.billNo = '', this.billId});

  factory MyMoney.advance(Map<String, dynamic> j) => MyMoney(Fmt.str(j['sa_date']), Fmt.toDouble(j['sa_amount']),
      [Fmt.str(j['sa_payment_mode']), Fmt.str(j['sa_remarks'])].where((s) => s.isNotEmpty).join(' · '));

  factory MyMoney.addition(Map<String, dynamic> j) => MyMoney(Fmt.str(j['sad_date']), Fmt.toDouble(j['sad_amount']),
      [Fmt.str(j['sad_type']), Fmt.str(j['sad_remarks'])].where((s) => s.isNotEmpty).join(' · '));

  factory MyMoney.purchase(Map<String, dynamic> j) {
    final id = Fmt.toInt(j['stp_bill_id']);
    return MyMoney(Fmt.str(j['stp_date']), Fmt.toDouble(j['stp_amount']), Fmt.str(j['stp_remarks']),
        billNo: Fmt.str(j['stp_bill_no']), billId: id > 0 ? id : null);
  }
}

/// A released salary (payslip list row, or the slip header from dbo.getSalarySlip).
class Payslip {
  final int id;
  final String month; // yyyy-MM
  final String monthName;
  final double gross;
  final double advances;
  final double purchases;
  final double incentives;
  final double bonus;
  final double net;
  final String paidMode;
  final String paidDate;
  // slip details
  final String code;
  final String name;
  final String designation;
  final String shop;
  final String payType;
  final double rate;
  final int days;
  final double hours;
  final String accountName;
  final String remarks;
  final String releasedBy;
  final String releasedDate;

  const Payslip({
    required this.id,
    this.month = '',
    this.monthName = '',
    this.gross = 0,
    this.advances = 0,
    this.purchases = 0,
    this.incentives = 0,
    this.bonus = 0,
    this.net = 0,
    this.paidMode = '',
    this.paidDate = '',
    this.code = '',
    this.name = '',
    this.designation = '',
    this.shop = '',
    this.payType = '',
    this.rate = 0,
    this.days = 0,
    this.hours = 0,
    this.accountName = '',
    this.remarks = '',
    this.releasedBy = '',
    this.releasedDate = '',
  });

  /// Reads both the list row (month, gross, …) and the slip header (sr_month, sr_gross, …).
  factory Payslip.fromJson(Map<String, dynamic> j) {
    String s(String a, [String? b]) => Fmt.str(j[a] ?? (b == null ? null : j[b]));
    double d(String a, [String? b]) => Fmt.toDouble(j[a] ?? (b == null ? null : j[b]));
    return Payslip(
      id: Fmt.toInt(j['sr_id']),
      month: s('sr_month', 'month'),
      monthName: s('sr_month_name', 'month_name'),
      gross: d('sr_gross', 'gross'),
      advances: d('sr_advances', 'advances'),
      purchases: d('sr_purchases', 'purchases'),
      incentives: d('sr_incentives', 'incentives'),
      bonus: d('sr_bonus', 'bonus'),
      net: d('sr_net', 'net'),
      paidMode: s('sr_paid_mode', 'paid_mode'),
      paidDate: s('sr_paid_date', 'paid_date'),
      code: s('e_code'),
      name: s('e_name'),
      designation: s('designation'),
      shop: s('shop'),
      payType: s('sr_pay_type'),
      rate: d('sr_rate'),
      days: Fmt.toInt(j['sr_days']),
      hours: d('sr_hours'),
      accountName: s('sr_account_name'),
      remarks: s('sr_remarks'),
      releasedBy: s('sr_released_by'),
      releasedDate: s('sr_released_date'),
    );
  }
}

/// Payslip with its advance, purchase and incentive / bonus lines.
class PayslipDetail {
  final Payslip slip;
  final List<MyMoney> advances;
  final List<MyMoney> purchases;
  final List<MyMoney> additions;
  const PayslipDetail(this.slip, this.advances, this.purchases, [this.additions = const []]);

  static PayslipDetail? fromJson(Map<String, dynamic> j) {
    if (j['slip'] is! Map) return null;
    List<Map<String, dynamic>> rows(dynamic v) =>
        v is List ? v.map((e) => Map<String, dynamic>.from(e as Map)).toList() : const [];
    return PayslipDetail(
      Payslip.fromJson(Map<String, dynamic>.from(j['slip'] as Map)),
      rows(j['advances'])
          .map((r) => MyMoney(Fmt.str(r['date']), Fmt.toDouble(r['amount']),
              [Fmt.str(r['mode']), Fmt.str(r['remarks'])].where((s) => s.isNotEmpty).join(' · ')))
          .toList(),
      rows(j['purchases'])
          .map((r) => MyMoney(Fmt.str(r['date']), Fmt.toDouble(r['amount']), Fmt.str(r['remarks']),
              billNo: Fmt.str(r['bill_no']), billId: Fmt.toInt(r['bill_id']) > 0 ? Fmt.toInt(r['bill_id']) : null))
          .toList(),
      rows(j['additions'])
          .map((r) => MyMoney(Fmt.str(r['date']), Fmt.toDouble(r['amount']),
              [Fmt.str(r['type']), Fmt.str(r['remarks'])].where((s) => s.isNotEmpty).join(' · ')))
          .toList(),
    );
  }
}

/// A shop I may start my day at.
class MyShop {
  final int id;
  final String name;
  final bool home;
  final bool locationSet;
  const MyShop(this.id, this.name, {this.home = false, this.locationSet = false});

  factory MyShop.fromJson(Map<String, dynamic> j) =>
      MyShop(Fmt.toInt(j['s_id']), Fmt.str(j['s_name']), home: j['home_yn'] == 'Y', locationSet: j['location_yn'] == 'Y');
}
