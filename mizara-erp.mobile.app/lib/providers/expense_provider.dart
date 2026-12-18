import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/format.dart';
import 'purchase_provider.dart' show SaveResult;

/// One shop expense (dbo.Expenses). Mode 'Purchase' rows come from Purchase Money and are read-only here.
class ExpenseEntry {
  int id;
  DateTime date;
  int shopId;
  String shopName;
  int? category;
  String categoryName;
  String description;
  String paidTo;
  double amount;
  String mode; // Cash / Bank / Purchase
  int? account;
  String accountName;
  String reference;
  String remarks;
  int? purchaseAdvance;
  String createdBy;
  int? pot; // money book pot a cash expense was paid from (null = cash box)
  bool sendPot = false; // only when the form could load the pots (older servers have none)

  ExpenseEntry({
    this.id = 0,
    DateTime? date,
    this.shopId = 0,
    this.shopName = '',
    this.category,
    this.categoryName = '',
    this.description = '',
    this.paidTo = '',
    this.amount = 0,
    this.mode = 'Cash',
    this.account,
    this.accountName = '',
    this.reference = '',
    this.remarks = '',
    this.purchaseAdvance,
    this.createdBy = '',
    this.pot,
  }) : date = date ?? DateUtils.dateOnly(DateTime.now());

  bool get isPurchase => mode == 'Purchase' || (purchaseAdvance ?? 0) > 0;

  factory ExpenseEntry.fromJson(Map<String, dynamic> j) {
    int? optInt(String k) => Fmt.toInt(j[k]) > 0 ? Fmt.toInt(j[k]) : null;
    return ExpenseEntry(
      id: Fmt.toInt(j['ex_id']),
      date: DateTime.tryParse(Fmt.str(j['ex_date'])) ?? DateTime.now(),
      shopId: Fmt.toInt(j['ex_shop']),
      shopName: Fmt.str(j['ex_shop_name']),
      category: optInt('ex_category'),
      categoryName: Fmt.str(j['ex_category_name']),
      description: Fmt.str(j['ex_description']),
      paidTo: Fmt.str(j['ex_paid_to']),
      amount: Fmt.toDouble(j['ex_amount']),
      mode: Fmt.str(j['ex_payment_mode']).isEmpty ? 'Cash' : Fmt.str(j['ex_payment_mode']),
      account: optInt('ex_account'),
      accountName: Fmt.str(j['ex_account_name']),
      reference: Fmt.str(j['ex_reference']),
      remarks: Fmt.str(j['ex_remarks']),
      purchaseAdvance: optInt('ex_purchase_advance'),
      createdBy: Fmt.str(j['ex_cre_by_name']),
      pot: optInt('ex_pot'),
    );
  }

  Map<String, dynamic> toJson(int userId) {
    String? opt(String s) => s.trim().isEmpty ? null : s.trim();
    return {
      'ex_id': id,
      'ex_date': Fmt.apiDate(date),
      'ex_shop': shopId,
      'ex_category': category,
      'ex_description': description.trim(),
      'ex_paid_to': opt(paidTo),
      'ex_amount': amount,
      'ex_payment_mode': mode,
      'ex_account': mode == 'Bank' ? account : null,
      'ex_reference': opt(reference),
      'ex_remarks': opt(remarks),
      if (sendPot) 'ex_pot': mode == 'Cash' ? (pot ?? 0) : null,
      'ex_upd_by': userId,
    };
  }
}

enum ExpensePeriod { today, last7, thisMonth, lastMonth }

extension ExpensePeriodLabel on ExpensePeriod {
  String get label => switch (this) {
        ExpensePeriod.today => 'Today',
        ExpensePeriod.last7 => 'Last 7 days',
        ExpensePeriod.thisMonth => 'This month',
        ExpensePeriod.lastMonth => 'Last month',
      };
}

/// Shop expenses (same API as the web Expenses page): list for a period, load / save / delete one.
class ExpenseProvider extends ChangeNotifier {
  List<ExpenseEntry> _items = [];
  bool _loading = false;
  String? _error;
  ExpensePeriod _period = ExpensePeriod.thisMonth;

  List<ExpenseEntry> get items => _items;
  bool get isLoading => _loading;
  String? get error => _error;
  ExpensePeriod get period => _period;
  double get total => _items.fold(0.0, (s, e) => s + e.amount);

  static (DateTime, DateTime) rangeFor(ExpensePeriod p, [DateTime? now]) {
    final t = DateUtils.dateOnly(now ?? DateTime.now());
    return switch (p) {
      ExpensePeriod.today => (t, t),
      ExpensePeriod.last7 => (t.subtract(const Duration(days: 6)), t),
      ExpensePeriod.thisMonth => (DateTime(t.year, t.month, 1), t),
      ExpensePeriod.lastMonth => (DateTime(t.year, t.month - 1, 1), DateTime(t.year, t.month, 0)),
    };
  }

  Future<void> setPeriod(ExpensePeriod p) async {
    _period = p;
    await load();
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    final (from, to) = rangeFor(_period);
    try {
      final res = await ApiService.post(ApiConstants.expenseListEndpoint, body: {
        'shop': 0,
        'category': 0,
        'payment_mode': '',
        'account': 0,
        'from_date': Fmt.apiDate(from),
        'to_date': Fmt.apiDate(to),
      });
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        _items = list.map((e) => ExpenseEntry.fromJson(Map<String, dynamic>.from(e))).toList();
      } else if (res.statusCode != 401) {
        _error = 'Could not load expenses (${res.statusCode}).';
      }
    } catch (_) {
      _error = 'Could not reach the server. Check your connection and pull to retry.';
    }
    _loading = false;
    notifyListeners();
  }

  void clear() {
    _items = [];
    _error = null;
  }

  Future<ExpenseEntry?> fetch(int id) async {
    try {
      final res = await ApiService.post(ApiConstants.expenseGetEndpoint, body: id);
      if (res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      final row = d is List ? (d.isEmpty ? null : d.first) : d;
      return row == null ? null : ExpenseEntry.fromJson(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  Future<SaveResult> save(ExpenseEntry e, int userId) =>
      _write(ApiConstants.expenseSaveEndpoint, e.toJson(userId));

  Future<SaveResult> delete(int id) => _write(ApiConstants.expenseDeleteEndpoint, id);

  Future<SaveResult> _write(String endpoint, Object body) async {
    try {
      final res = await ApiService.post(endpoint, body: body);
      if (res.statusCode != 200) return SaveResult(0, 'Server error (${res.statusCode})');
      final d = jsonDecode(res.body);
      final row = d is List ? (d.isEmpty ? {} : d.first) : d;
      return SaveResult(Fmt.toInt(row['id']), Fmt.str(row['message']));
    } catch (_) {
      return const SaveResult(0, 'Could not reach the server. Check your connection and try again.');
    }
  }
}
