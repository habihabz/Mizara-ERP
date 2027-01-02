import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/services/qbizo_api.dart';
import '../core/utils/format.dart';
import '../models/purchase_model.dart';

/// Result of a write call: id > 0 = success (DbResult from the server).
class SaveResult {
  final int id;
  final String message;
  const SaveResult(this.id, this.message);
  bool get ok => id > 0;
}

/// Purchase entry (Purchase Money): list, lookups, load / save / delete one entry, bill copy upload.
class PurchaseProvider extends ChangeNotifier {
  List<PurchaseEntry> _items = [];
  bool _loading = false;
  String? _error;
  String _status = 'Open'; // '' = all, Open, Settled, Unposted

  List<Lookup> shops = [];
  List<Lookup> accounts = [];
  List<Lookup> categories = [];
  List<String> suppliers = [];
  bool _lookupsLoaded = false;

  /// Qbizo supplier names (Accounts Payable accounts); null = Qbizo not reachable / no access: names are typed freely.
  List<String>? qbizoSuppliers;
  bool qbizoLoading = false;

  Future<void> loadQbizoSuppliers() async {
    if (qbizoLoading) return;
    qbizoLoading = true;
    notifyListeners();
    try {
      final rows = await QbizoApi.rows('supplierNames', {});
      final list = rows.map((r) => Fmt.str(r['supplier']).trim()).where((s) => s.isNotEmpty).toList();
      qbizoSuppliers = list.isEmpty ? null : list;
    } catch (_) {
      qbizoSuppliers = null;
    }
    qbizoLoading = false;
    notifyListeners();
  }

  static String supplierKey(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// The Qbizo spelling of a typed supplier name, or null when it is not a Qbizo supplier.
  String? qbizoName(String name) {
    final k = supplierKey(name);
    if (k.isEmpty) return null;
    for (final s in qbizoSuppliers ?? const <String>[]) {
      if (supplierKey(s) == k) return s;
    }
    return null;
  }

  List<PurchaseEntry> get items => _items;
  bool get isLoading => _loading;
  String? get error => _error;
  String get status => _status;

  double get openBalance =>
      _items.where((p) => p.status == 'Open').fold(0.0, (s, p) => s + p.balance);

  Future<void> setStatus(String status) async {
    _status = status;
    await load();
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final to = DateTime.now();
      final from = DateTime(to.year, to.month - 3, 1);
      final res = await ApiService.post(ApiConstants.purchaseListEndpoint, body: {
        'shop': 0,
        'status': _status,
        'from_date': Fmt.apiDate(from),
        'to_date': Fmt.apiDate(to),
      });
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        _items = list.map((e) => PurchaseEntry.fromJson(Map<String, dynamic>.from(e))).toList();
      } else if (res.statusCode != 401) {
        _error = 'Could not load purchases (${res.statusCode}).';
      }
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    _loading = false;
    notifyListeners();
  }

  Future<void> loadLookups({bool force = false}) async {
    if (_lookupsLoaded && !force) return;
    try {
      final results = await Future.wait([
        ApiService.post(ApiConstants.shopsEndpoint, body: {}),
        ApiService.post(ApiConstants.bankAccountsEndpoint, body: 0),
        ApiService.post(ApiConstants.getMasterDatasByTypeEndpoint, body: {'type': 'Expense Category'}),
        ApiService.post(ApiConstants.suppliersEndpoint, body: {}),
      ]);
      List decode(int i) => results[i].statusCode == 200 ? (jsonDecode(results[i].body) as List) : const [];

      shops = decode(0)
          .where((s) => Fmt.str(s['s_active_yn']) != 'N')
          .map((s) => Lookup(Fmt.toInt(s['s_id']), Fmt.str(s['s_name'])))
          .toList();
      accounts = decode(1)
          .where((a) => Fmt.str(a['ba_active_yn']) != 'N')
          .map((a) => Lookup(Fmt.toInt(a['ba_id']), Fmt.str(a['ba_name']),
              shop: Fmt.toInt(a['ba_shop']) > 0 ? Fmt.toInt(a['ba_shop']) : null, type: Fmt.str(a['ba_type'])))
          .toList();
      categories = decode(2)
          .where((c) => Fmt.str(c['md_active_yn']) != 'N')
          .map((c) => Lookup(Fmt.toInt(c['md_id']), Fmt.str(c['md_name'])))
          .toList();
      suppliers = decode(3)
          .where((s) => Fmt.str(s['s_active_yn']) != 'N')
          .map((s) => Fmt.str(s['s_name']))
          .where((n) => n.isNotEmpty)
          .toList();
      _lookupsLoaded = results.every((r) => r.statusCode == 200);
      notifyListeners();
    } catch (_) {
      // the form shows empty pickers; the user can retry by reopening it
    }
  }

  /// Bank accounts usable for a shop: the shop's own plus shared (no shop) accounts.
  List<Lookup> accountsFor(int shop) =>
      accounts.where((a) => a.shop == null || shop == 0 || a.shop == shop).toList();

  Future<(PurchaseEntry, List<PurchaseBill>, List<TripExpense>)?> fetch(int id) async {
    final res = await Future.wait([
      ApiService.post(ApiConstants.purchaseGetEndpoint, body: id),
      ApiService.post(ApiConstants.purchaseBillsEndpoint, body: id),
      ApiService.post(ApiConstants.purchaseExpensesEndpoint, body: id),
    ]);
    if (res.any((r) => r.statusCode != 200)) return null;
    final head = jsonDecode(res[0].body);
    final pa = PurchaseEntry.fromJson(Map<String, dynamic>.from(head is List ? head.first : head));
    final bills = (jsonDecode(res[1].body) as List)
        .map((e) => PurchaseBill.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final trip = (jsonDecode(res[2].body) as List)
        .map((e) => TripExpense.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return (pa, bills, trip);
  }

  Future<SaveResult> save({
    required PurchaseEntry p,
    required List<PurchaseBill> bills,
    required List<TripExpense> trip,
    required bool settle,
    required int userId,
  }) async {
    final bankReturned = settle ? p.bankReturned : 0.0;
    final body = {
      'pa_id': p.id,
      'pa_date': Fmt.apiDate(p.date),
      'pa_shop': p.shopId,
      'pa_person': p.person.trim().isEmpty ? null : p.person.trim(),
      'pa_purpose': p.purpose.trim().isEmpty ? null : p.purpose.trim(),
      'pa_supplier': null,
      'pa_cash_taken': p.cashTaken,
      'pa_bank_taken': p.bankTaken,
      'pa_bank_account': p.bankTaken > 0 ? p.bankAccount : null,
      'pa_bank_reference': p.bankReference.trim().isEmpty ? null : p.bankReference.trim(),
      'settle': settle ? 'Y' : 'N',
      'pa_settle_date': settle && p.settleDate != null ? Fmt.apiDate(p.settleDate!) : null,
      'pa_cash_returned': settle ? p.cashReturned : 0,
      'pa_bank_returned': bankReturned,
      'pa_return_account': bankReturned > 0 ? p.returnAccount : null,
      'pa_pot': p.pot ?? 0,
      'pa_return_pot': settle ? (p.returnPot ?? 0) : 0,
      'pa_extra_pots': PotExtra.encode(p.extras),
      'pa_take_denoms': p.takeDenoms ?? '[]',
      'pa_return_denoms': p.returnDenoms ?? '[]',
      'pa_remarks': p.remarks.trim().isEmpty ? null : p.remarks.trim(),
      'pa_upd_by': userId,
      'bills': bills.map((b) => b.toJson(p.date)).toList(),
      'expenses': trip.map((e) => e.toJson(p.date, p.shopId)).toList(),
    };
    try {
      final res = await ApiService.post(ApiConstants.purchaseSaveEndpoint, body: body);
      if (res.statusCode != 200) return SaveResult(0, 'Server error (${res.statusCode})');
      return _result(res.body);
    } catch (_) {
      return const SaveResult(0, 'Could not reach the server. Check your connection and try again.');
    }
  }

  Future<SaveResult> delete(int id) async {
    try {
      final res = await ApiService.post(ApiConstants.purchaseDeleteEndpoint, body: id);
      if (res.statusCode != 200) return SaveResult(0, 'Server error (${res.statusCode})');
      return _result(res.body);
    } catch (_) {
      return const SaveResult(0, 'Could not reach the server.');
    }
  }

  SaveResult _result(String body) {
    final d = jsonDecode(body);
    final row = d is List ? (d.isEmpty ? {} : d.first) : d;
    return SaveResult(Fmt.toInt(row['id']), Fmt.str(row['message']));
  }

  /// Uploads a bill copy; returns (file_path, file_name) or throws with the server's message.
  Future<(String, String)> uploadBill(Uint8List bytes, String filename) async {
    final res = await ApiService.uploadFile(ApiConstants.purchaseUploadBillEndpoint, bytes: bytes, filename: filename);
    final d = jsonDecode(res.body);
    if (res.statusCode != 200) throw Exception(Fmt.str(d['message']).isEmpty ? 'Upload failed' : d['message']);
    return (Fmt.str(d['file_path']), Fmt.str(d['file_name']));
  }

  Future<Uint8List?> billFile(String path) async {
    final res = await ApiService.post(ApiConstants.purchaseBillFileEndpoint, body: {'file_path': path});
    return res.statusCode == 200 ? res.bodyBytes : null;
  }
}
