import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/services/qbizo_api.dart';
import '../core/utils/format.dart';

/// Today's / this month's KPIs from getMobileDashboard (one row, md_* columns).
class DashboardProvider extends ChangeNotifier {
  Map<String, dynamic>? _data;
  bool _loading = false;
  String? _error;
  DateTime? _loadedAt;
  int _shop = 0;

  // Shop (till) sales from Qbizo: today, this month and yesterday (for the comparison). Null = not loaded / no access.
  Map<String, dynamic>? _tillToday;
  Map<String, dynamic>? _tillMonth;
  Map<String, dynamic>? _tillYesterday;
  bool _tillNoAccess = false;
  String? _tillError;

  Map<String, dynamic>? get data => _data;
  bool get isLoading => _loading;
  String? get error => _error;
  DateTime? get loadedAt => _loadedAt;
  int get shop => _shop;
  Map<String, dynamic>? get tillToday => _tillToday;
  Map<String, dynamic>? get tillMonth => _tillMonth;
  Map<String, dynamic>? get tillYesterday => _tillYesterday;
  bool get tillNoAccess => _tillNoAccess;
  String? get tillError => _tillError;

  Future<void> setShop(int shop) async {
    _shop = shop;
    await load();
  }

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    final till = _loadTill();
    try {
      final res = await ApiService.post(ApiConstants.mobileDashboardEndpoint, body: {'rp_shop': _shop});
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body);
        if (list is List && list.isNotEmpty) {
          _data = Map<String, dynamic>.from(list.first as Map);
          _loadedAt = DateTime.now();
        }
      } else if (res.statusCode != 401) {
        _error = 'Could not load the dashboard (${res.statusCode}).';
      }
    } catch (e) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    await till;
    _loading = false;
    notifyListeners();
  }

  void clear() {
    _data = null;
    _tillToday = null;
    _tillMonth = null;
    _tillYesterday = null;
    _tillNoAccess = false;
    _tillError = null;
    _loadedAt = null;
    notifyListeners();
  }

  Future<void> _loadTill() async {
    final now = DateTime.now();
    final today = Fmt.apiDate(now);
    final monthStart = Fmt.apiDate(DateTime(now.year, now.month, 1));
    final yesterday = Fmt.apiDate(DateTime(now.year, now.month, now.day - 1));
    try {
      final r = await Future.wait([
        _summary(today, today),
        _summary(monthStart, today),
        _summary(yesterday, yesterday),
      ]);
      _tillToday = r[0];
      _tillMonth = r[1];
      _tillYesterday = r[2];
      _tillNoAccess = false;
      _tillError = null;
    } on QbizoNoAccess {
      _tillNoAccess = true;
    } catch (e) {
      _tillError = e is QbizoFailed ? e.message : (e is QbizoSignedOut ? null : 'Could not load shop sales.');
    }
  }

  Future<Map<String, dynamic>> _summary(String from, String to) async {
    final rows = await QbizoApi.rows('summary', {'from': from, 'to': to});
    return rows.isEmpty ? <String, dynamic>{} : rows.first;
  }
}

