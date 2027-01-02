import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/format.dart';
import 'purchase_provider.dart' show SaveResult;
import '../models/my_staff.dart';
import '../core/services/location_service.dart';

/// A staff member (dbo.Employees). Pay type: Fixed (rate = month), Daily (rate = per day present), Hourly (rate = per hour).
class Staff {
  final int id;
  final String code;
  final String name;
  final String payType;
  final double rate;
  final int shopId;
  final bool active;
  const Staff({required this.id, this.code = '', this.name = '', this.payType = 'Fixed', this.rate = 0, this.shopId = 0, this.active = true});

  factory Staff.fromJson(Map<String, dynamic> j) => Staff(
        id: Fmt.toInt(j['e_id']),
        code: Fmt.str(j['e_code']),
        name: Fmt.str(j['e_name']),
        payType: Fmt.str(j['e_pay_type']).isEmpty ? 'Fixed' : Fmt.str(j['e_pay_type']),
        rate: Fmt.toDouble(j['e_salary']),
        shopId: Fmt.toInt(j['e_shop']),
        active: Fmt.str(j['e_active_yn']) != 'N',
      );

  String get rateLabel => '${Fmt.money(rate, compact: true)} ${StaffProvider.payUnit(payType)}';
}

/// One attendance day: start and end time (end empty = still working; hours counted once it is set).
class AttendanceEntry {
  int id;
  int employee;
  String employeeName;
  String payType;
  double rate;
  DateTime date;
  TimeOfDay? start;
  TimeOfDay? end;
  double hours;
  String remarks;
  // shop worked at (0 = home shop), self check-in and corrections
  int shopId;
  String shopName;
  String method; // Supervisor / GPS / Wi-Fi
  int? distance;
  bool self;
  bool corrected;
  String origStart; // times first entered (when corrected)
  String origEnd;
  String correctedBy;

  AttendanceEntry({
    this.id = 0,
    this.employee = 0,
    this.employeeName = '',
    this.payType = '',
    this.rate = 0,
    DateTime? date,
    this.start,
    this.end,
    this.hours = 0,
    this.remarks = '',
    this.shopId = 0,
    this.shopName = '',
    this.method = '',
    this.distance,
    this.self = false,
    this.corrected = false,
    this.origStart = '',
    this.origEnd = '',
    this.correctedBy = '',
  }) : date = date ?? DateUtils.dateOnly(DateTime.now());

  /// Editable copy (the sheet changes times without touching the loaded row).
  AttendanceEntry copy() => AttendanceEntry(
        id: id, employee: employee, employeeName: employeeName, payType: payType, rate: rate, date: date, start: start, end: end,
        hours: hours, remarks: remarks, shopId: shopId, shopName: shopName, method: method, distance: distance, self: self,
        corrected: corrected, origStart: origStart, origEnd: origEnd, correctedBy: correctedBy);

  /// How the day was started: "GPS 40 m", "Shop Wi-Fi" or "Supervisor".
  String get methodLabel => switch (method) {
        'GPS' => distance == null ? 'GPS' : 'GPS $distance m',
        'Wi-Fi' => 'Shop Wi-Fi',
        'Import' => 'Imported',
        '' => '',
        _ => 'Supervisor',
      };

  static TimeOfDay? parseTime(dynamic v) {
    final s = Fmt.str(v);
    if (s.length < 4 || !s.contains(':')) return null;
    final p = s.split(':');
    final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  static String fmtTime(TimeOfDay? t) =>
      t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Hours between start and end (0 when the end is missing or not after the start).
  static double hoursBetween(TimeOfDay? s, TimeOfDay? e) {
    if (s == null || e == null) return 0;
    final mins = (e.hour * 60 + e.minute) - (s.hour * 60 + s.minute);
    return mins > 0 ? (mins / 60.0) : 0;
  }

  /// Pay for this day: Daily = rate, Hourly = hours x rate, Fixed = 0 (paid monthly).
  double get pay => payType == 'Daily' ? rate : payType == 'Hourly' ? hoursBetween(start, end) * rate : 0;

  factory AttendanceEntry.fromJson(Map<String, dynamic> j) => AttendanceEntry(
        id: Fmt.toInt(j['a_id']),
        employee: Fmt.toInt(j['a_employee']),
        employeeName: Fmt.str(j['a_employee_name']),
        payType: Fmt.str(j['a_pay_type']),
        rate: Fmt.toDouble(j['a_salary']),
        date: Fmt.date(j['a_date']) ?? DateTime.now(),
        start: parseTime(j['a_start_time']),
        end: parseTime(j['a_end_time']),
        hours: Fmt.toDouble(j['a_hours']),
        remarks: Fmt.str(j['a_remarks']),
        shopId: Fmt.toInt(j['a_shop']),
        shopName: Fmt.str(j['a_shop_name']),
        method: Fmt.str(j['a_start_method']),
        distance: j['a_start_distance_m'] == null ? null : Fmt.toInt(j['a_start_distance_m']),
        self: j['a_self_yn'] == 'Y',
        corrected: j['a_corrected_yn'] == 'Y',
        origStart: Fmt.str(j['a_orig_start']).trim(),
        origEnd: Fmt.str(j['a_orig_end']).trim(),
        correctedBy: Fmt.str(j['a_upd_by_name']),
      );

  Map<String, dynamic> toJson(int userId) => {
        'a_id': id,
        'a_employee': employee,
        'a_date': Fmt.apiDate(date),
        'a_start_time': fmtTime(start),
        'a_end_time': end == null ? null : fmtTime(end),
        'a_remarks': remarks.trim(),
        'a_cre_by': userId,
        'a_shop': shopId,
      };
}

/// One row of the monthly salary sheet (dbo.getSalarySheet).
class SalaryRow {
  final int employee;
  final String code;
  final String name;
  final String designation;
  final String payType;
  final double rate;
  final String month; // yyyy-MM
  final int days;
  final double hours;
  final int openDays;
  final double gross;
  final double advances;
  final int advanceCount;
  final double purchases;
  final int purchaseCount;
  final double incentives;
  final double bonus;
  final int additionCount;
  final double net;
  final int? releaseId; // set when the month is released (payslip; figures frozen)
  final String paidDate;
  final String paidMode;
  final String paidFrom; // money book pot or bank account
  final String paidDenoms; // notes handed over, JSON [{t, d, c}]
  final int shop; // home shop (0 = none)

  const SalaryRow({
    required this.employee,
    this.code = '',
    this.name = '',
    this.designation = '',
    this.payType = 'Fixed',
    this.rate = 0,
    this.month = '',
    this.days = 0,
    this.hours = 0,
    this.openDays = 0,
    this.gross = 0,
    this.advances = 0,
    this.advanceCount = 0,
    this.purchases = 0,
    this.purchaseCount = 0,
    this.incentives = 0,
    this.bonus = 0,
    this.additionCount = 0,
    this.net = 0,
    this.releaseId,
    this.paidDate = '',
    this.paidMode = '',
    this.paidFrom = '',
    this.paidDenoms = '',
    this.shop = 0,
  });

  factory SalaryRow.fromJson(Map<String, dynamic> j) => SalaryRow(
        employee: Fmt.toInt(j['ss_employee']),
        code: Fmt.str(j['ss_employee_code']),
        name: Fmt.str(j['ss_employee_name']),
        designation: Fmt.str(j['ss_designation']),
        payType: Fmt.str(j['ss_pay_type']),
        rate: Fmt.toDouble(j['ss_rate']),
        month: Fmt.str(j['ss_month']),
        days: Fmt.toInt(j['ss_days']),
        hours: Fmt.toDouble(j['ss_hours']),
        openDays: Fmt.toInt(j['ss_open_days']),
        gross: Fmt.toDouble(j['ss_gross']),
        advances: Fmt.toDouble(j['ss_advances']),
        advanceCount: Fmt.toInt(j['ss_advance_count']),
        purchases: Fmt.toDouble(j['ss_purchases']),
        purchaseCount: Fmt.toInt(j['ss_purchase_count']),
        incentives: Fmt.toDouble(j['ss_incentives']),
        bonus: Fmt.toDouble(j['ss_bonus']),
        additionCount: Fmt.toInt(j['ss_addition_count']),
        net: Fmt.toDouble(j['ss_net']),
        releaseId: Fmt.toInt(j['ss_release_id']) > 0 ? Fmt.toInt(j['ss_release_id']) : null,
        paidDate: Fmt.str(j['ss_paid_date']),
        paidMode: Fmt.str(j['ss_paid_mode']),
        paidFrom: Fmt.str(j['ss_paid_from']),
        paidDenoms: Fmt.str(j['ss_paid_denoms']),
        shop: Fmt.toInt(j['ss_shop']),
      );

  bool get released => releaseId != null;

  double get deductions => advances + purchases;
  double get additions => incentives + bonus;
}

/// Incentive or bonus (dbo.SalaryAdditions) — added to the salary of [month] and paid with it.
class AdditionEntry {
  int id;
  int employee;
  String employeeName;
  String type; // Incentive / Bonus
  DateTime date;
  DateTime month;
  double amount;
  String remarks;
  String createdBy;

  AdditionEntry({
    this.id = 0,
    this.employee = 0,
    this.employeeName = '',
    this.type = 'Incentive',
    DateTime? date,
    DateTime? month,
    this.amount = 0,
    this.remarks = '',
    this.createdBy = '',
  })  : date = date ?? DateUtils.dateOnly(DateTime.now()),
        month = StaffProvider.monthStart(month ?? date ?? DateTime.now());

  factory AdditionEntry.fromJson(Map<String, dynamic> j) => AdditionEntry(
        id: Fmt.toInt(j['sad_id']),
        employee: Fmt.toInt(j['sad_employee']),
        employeeName: Fmt.str(j['sad_employee_name']),
        type: Fmt.str(j['sad_type']) == 'Bonus' ? 'Bonus' : 'Incentive',
        date: Fmt.date(j['sad_date']),
        month: Fmt.date(j['sad_month']),
        amount: Fmt.toDouble(j['sad_amount']),
        remarks: Fmt.str(j['sad_remarks']),
        createdBy: Fmt.str(j['sad_cre_by_name']),
      );

  Map<String, dynamic> toJson(int userId) => {
        'sad_id': id,
        'sad_employee': employee,
        'sad_type': type,
        'sad_date': Fmt.apiDate(date),
        'sad_month': Fmt.apiDate(month),
        'sad_amount': amount,
        'sad_remarks': remarks.trim(),
        'sad_cre_by': userId,
      };
}

/// Salary advance (dbo.SalaryAdvances) — deducted from the salary of [month].
class AdvanceEntry {
  int id;
  int employee;
  String employeeName;
  DateTime date;
  DateTime month;
  double amount;
  String mode; // Cash / Bank
  int? account;
  String accountName;
  int? pot; // cash: money book pot (null = cash box)
  String potName;
  String? denoms; // notes handed over, JSON [{t, d, c}]; total = amount
  String remarks;
  String createdBy;

  AdvanceEntry({
    this.id = 0,
    this.employee = 0,
    this.employeeName = '',
    DateTime? date,
    DateTime? month,
    this.amount = 0,
    this.mode = 'Cash',
    this.account,
    this.accountName = '',
    this.pot,
    this.potName = '',
    this.denoms,
    this.remarks = '',
    this.createdBy = '',
  })  : date = date ?? DateUtils.dateOnly(DateTime.now()),
        month = StaffProvider.monthStart(month ?? date ?? DateTime.now());

  factory AdvanceEntry.fromJson(Map<String, dynamic> j) => AdvanceEntry(
        id: Fmt.toInt(j['sa_id']),
        employee: Fmt.toInt(j['sa_employee']),
        employeeName: Fmt.str(j['sa_employee_name']),
        date: Fmt.date(j['sa_date']),
        month: Fmt.date(j['sa_month']),
        amount: Fmt.toDouble(j['sa_amount']),
        mode: Fmt.str(j['sa_payment_mode']).isEmpty ? 'Cash' : Fmt.str(j['sa_payment_mode']),
        account: Fmt.toInt(j['sa_account']) > 0 ? Fmt.toInt(j['sa_account']) : null,
        accountName: Fmt.str(j['sa_account_name']),
        pot: Fmt.toInt(j['sa_pot']) > 0 ? Fmt.toInt(j['sa_pot']) : null,
        potName: Fmt.str(j['sa_pot_name']),
        denoms: Fmt.str(j['sa_denoms']).isEmpty ? null : Fmt.str(j['sa_denoms']),
        remarks: Fmt.str(j['sa_remarks']),
        createdBy: Fmt.str(j['sa_cre_by_name']),
      );

  Map<String, dynamic> toJson(int userId) => {
        'sa_id': id,
        'sa_employee': employee,
        'sa_date': Fmt.apiDate(date),
        'sa_month': Fmt.apiDate(month),
        'sa_amount': amount,
        'sa_payment_mode': mode,
        'sa_account': mode == 'Bank' ? account : null,
        'sa_pot': mode == 'Cash' ? pot : null,
        'sa_denoms': mode == 'Cash' ? denoms : null,
        'sa_remarks': remarks.trim(),
        'sa_cre_by': userId,
      };
}

/// Goods a staff member bought in the shop (dbo.StaffPurchases), linked to the till bill; deducted from [month].
class StaffPurchaseEntry {
  int id;
  int employee;
  String employeeName;
  DateTime date;
  DateTime month;
  String billNo;
  int? billId;
  double amount;
  String remarks;
  String createdBy;

  StaffPurchaseEntry({
    this.id = 0,
    this.employee = 0,
    this.employeeName = '',
    DateTime? date,
    DateTime? month,
    this.billNo = '',
    this.billId,
    this.amount = 0,
    this.remarks = '',
    this.createdBy = '',
  })  : date = date ?? DateUtils.dateOnly(DateTime.now()),
        month = StaffProvider.monthStart(month ?? date ?? DateTime.now());

  factory StaffPurchaseEntry.fromJson(Map<String, dynamic> j) => StaffPurchaseEntry(
        id: Fmt.toInt(j['stp_id']),
        employee: Fmt.toInt(j['stp_employee']),
        employeeName: Fmt.str(j['stp_employee_name']),
        date: Fmt.date(j['stp_date']),
        month: Fmt.date(j['stp_month']),
        billNo: Fmt.str(j['stp_bill_no']),
        billId: Fmt.toInt(j['stp_bill_id']) > 0 ? Fmt.toInt(j['stp_bill_id']) : null,
        amount: Fmt.toDouble(j['stp_amount']),
        remarks: Fmt.str(j['stp_remarks']),
        createdBy: Fmt.str(j['stp_cre_by_name']),
      );

  Map<String, dynamic> toJson(int userId) => {
        'stp_id': id,
        'stp_employee': employee,
        'stp_date': Fmt.apiDate(date),
        'stp_month': Fmt.apiDate(month),
        'stp_bill_no': billNo.trim().isEmpty ? null : billNo.trim(),
        'stp_bill_id': billNo.trim().isEmpty ? null : billId,
        'stp_amount': amount,
        'stp_remarks': remarks.trim(),
        'stp_cre_by': userId,
      };
}

/// Staff attendance and salary: same API as the web HR pages (Attendance, Salary Sheet, Advances, Staff Purchases).
class StaffProvider extends ChangeNotifier {
  List<Staff> _staff = [];
  bool _staffLoaded = false;

  List<Staff> get staff => _staff;
  List<Staff> get activeStaff => _staff.where((s) => s.active).toList();

  static DateTime monthStart(DateTime d) => DateTime(d.year, d.month, 1);
  static String monthKey(DateTime d) => DateFormat('yyyy-MM').format(d);
  static String monthLabel(DateTime d) => DateFormat('MMMM yyyy').format(d);
  static String payUnit(String payType) => payType == 'Daily' ? '/ day' : payType == 'Hourly' ? '/ hour' : '/ month';

  /// Gross pay by pay type — same rule as dbo.getSalarySheet.
  static double grossPay(String payType, double rate, int days, double hours) => switch (payType) {
        'Daily' => days * rate,
        'Hourly' => hours * rate,
        _ => rate,
      };

  Staff? byId(int id) {
    for (final s in _staff) {
      if (s.id == id) return s;
    }
    return null;
  }

  void clear() {
    _staff = [];
    _staffLoaded = false;
  }

  Future<void> loadStaff({bool force = false}) async {
    if (_staffLoaded && !force) return;
    try {
      final list = await _list(ApiConstants.employeesEndpoint, {});
      _staff = list.map(Staff.fromJson).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _staffLoaded = true;
      notifyListeners();
    } catch (_) {/* screens show their own error */}
  }

  Future<List<AttendanceEntry>> attendances(DateTime from, DateTime to, {int employee = 0}) async =>
      (await _list(ApiConstants.attendanceListEndpoint,
              {'employee': employee, 'from_date': Fmt.apiDate(from), 'to_date': Fmt.apiDate(to)}))
          .map(AttendanceEntry.fromJson)
          .toList();

  Future<SaveResult> saveAttendance(AttendanceEntry a, int userId) => _write(ApiConstants.attendanceSaveEndpoint, a.toJson(userId));

  Future<SaveResult> deleteAttendance(int id) => _write(ApiConstants.attendanceDeleteEndpoint, id);

  /// Earlier days (last 62) that have no end time — attendance managers fix them.
  Future<List<Map<String, dynamic>>> openAttendanceDays() async {
    final j = await _map(ApiConstants.attendanceBoardEndpoint, {'date': null, 'shop': 0});
    final d = j['openDays'];
    return d is List ? d.map((e) => Map<String, dynamic>.from(e as Map)).toList() : const [];
  }

  Future<List<SalaryRow>> salarySheet(DateTime month, {int employee = 0}) async =>
      (await _list(ApiConstants.salarySheetEndpoint, {'employee': employee, 'shop': 0, 'month': monthKey(month)}))
          .map(SalaryRow.fromJson)
          .toList();

  Future<List<AdvanceEntry>> advances(DateTime? month, {int employee = 0}) async =>
      (await _list(ApiConstants.salaryAdvancesEndpoint,
              {'employee': employee, 'shop': 0, 'month': month == null ? '' : monthKey(month)}))
          .map(AdvanceEntry.fromJson)
          .toList();

  Future<SaveResult> saveAdvance(AdvanceEntry a, int userId) => _write(ApiConstants.salaryAdvanceSaveEndpoint, a.toJson(userId));
  Future<SaveResult> deleteAdvance(int id) => _write(ApiConstants.salaryAdvanceDeleteEndpoint, id);

  Future<List<StaffPurchaseEntry>> purchases(DateTime? month, {int employee = 0}) async =>
      (await _list(ApiConstants.staffPurchasesEndpoint,
              {'employee': employee, 'shop': 0, 'month': month == null ? '' : monthKey(month)}))
          .map(StaffPurchaseEntry.fromJson)
          .toList();

  Future<SaveResult> savePurchase(StaffPurchaseEntry p, int userId) => _write(ApiConstants.staffPurchaseSaveEndpoint, p.toJson(userId));
  Future<SaveResult> deletePurchase(int id) => _write(ApiConstants.staffPurchaseDeleteEndpoint, id);

  Future<List<AdditionEntry>> additions(DateTime? month, {int employee = 0}) async =>
      (await _list(ApiConstants.salaryAdditionsEndpoint,
              {'employee': employee, 'shop': 0, 'month': month == null ? '' : monthKey(month)}))
          .map(AdditionEntry.fromJson)
          .toList();

  Future<SaveResult> saveAddition(AdditionEntry a, int userId) => _write(ApiConstants.salaryAdditionSaveEndpoint, a.toJson(userId));
  Future<SaveResult> deleteAddition(int id) => _write(ApiConstants.salaryAdditionDeleteEndpoint, id);

  // ───────── my attendance & pay (own data only) ─────────
  Future<MyStaffHome> myHome(DateTime month) async =>
      MyStaffHome.fromJson(await _map(ApiConstants.myStaffHomeEndpoint, {'month': monthKey(month)}));

  /// Start / end my day. Sends the phone location when it can be read; the server also accepts the shop Wi-Fi
  /// (shop internet IP) without a location. [locationNote] explains why the location was missing.
  /// [shop] = shop chosen when starting (0 = home shop).
  Future<(SaveResult, String?)> myDay({required bool start, int shop = 0}) async {
    final (loc, note) = await LocationService.current();
    final res = await _write(start ? ApiConstants.startMyAttendanceEndpoint : ApiConstants.endMyAttendanceEndpoint,
        {...?loc?.toJson(), if (start && shop > 0) 'shop': shop});
    return (res, note);
  }

  Future<PayslipDetail?> payslip(int id) async => PayslipDetail.fromJson(await _map(ApiConstants.salarySlipEndpoint, id));

  /// Supervisor: release a month's salary (freezes it as a payslip and locks the month).
  /// Cash: [pot] = money book pot, [denoms] = notes handed over. [amount] above the [net] is added as [extraType] (Incentive / Bonus).
  Future<SaveResult> releaseSalary(
          {required int employee, required DateTime month, required String mode, int? account, required DateTime paidDate, String remarks = '',
          int? pot, String? denoms, required double amount, required double net, String? extraType}) =>
      _write(ApiConstants.releaseSalaryEndpoint, {
        'employee': employee,
        'month': monthKey(month),
        'paid_mode': mode,
        'account': mode == 'Bank' ? account : null,
        'paid_date': Fmt.apiDate(paidDate),
        'remarks': remarks,
        'pot': mode == 'Cash' ? pot : null,
        'denoms': denoms,
        'amount': amount,
        'net': net,
        'extra_type': extraType,
      });

  Future<SaveResult> unreleaseSalary(int id) => _write(ApiConstants.unreleaseSalaryEndpoint, id);

  // ───────── http ─────────
  /// Throws a readable message on failure.
  Future<List<Map<String, dynamic>>> _list(String endpoint, Object body) async {
    final res = await ApiService.post(endpoint, body: body);
    if (res.statusCode == 401) throw 'Your session ended. Please sign in again.';
    if (res.statusCode != 200) {
      String msg = 'Server error (${res.statusCode})';
      try {
        final j = jsonDecode(res.body);
        if (j is Map && j['message'] != null) msg = j['message'].toString();
      } catch (_) {}
      throw msg;
    }
    final d = jsonDecode(res.body);
    return d is List ? d.map((e) => Map<String, dynamic>.from(e as Map)).toList() : const [];
  }

  Future<Map<String, dynamic>> _map(String endpoint, Object body) async {
    final res = await ApiService.post(endpoint, body: body);
    if (res.statusCode == 401) throw 'Your session ended. Please sign in again.';
    Map<String, dynamic> j = {};
    try {
      final d = jsonDecode(res.body);
      if (d is Map) j = Map<String, dynamic>.from(d);
    } catch (_) {}
    if (res.statusCode != 200) throw Fmt.str(j['message']).isEmpty ? 'Server error (${res.statusCode})' : Fmt.str(j['message']);
    return j;
  }

  Future<SaveResult> _write(String endpoint, Object body) async {
    try {
      final res = await ApiService.post(endpoint, body: body);
      Map<String, dynamic> row = {};
      try {
        final d = jsonDecode(res.body);
        final r = d is List ? (d.isEmpty ? {} : d.first) : d;
        if (r is Map) row = Map<String, dynamic>.from(r);
      } catch (_) {}
      if (res.statusCode != 200) {
        return SaveResult(0, Fmt.str(row['message']).isEmpty ? 'Server error (${res.statusCode})' : Fmt.str(row['message']));
      }
      return SaveResult(Fmt.toInt(row['id']), Fmt.str(row['message']));
    } catch (_) {
      return const SaveResult(0, 'Could not reach the server. Check your connection and try again.');
    }
  }
}
