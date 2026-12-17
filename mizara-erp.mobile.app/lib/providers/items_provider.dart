import 'package:flutter/material.dart';
import '../core/services/qbizo_api.dart';

/// Item lookup in the shop till (Qbizo): report "itemSearch" {q, limit} — every word must appear in the code, name,
/// descriptions, alias, part no, HSN, group, category or a barcode. Details: [ItemsProvider.detail] ("itemDetail").
class ItemsProvider extends ChangeNotifier {
  static const int pageSize = 60;

  String _query = '';
  List<QbizoRow> _results = [];
  bool _loading = false;
  bool _noAccess = false;
  String? _error;
  int _gen = 0;

  String get query => _query;
  List<QbizoRow> get results => _results;
  bool get isLoading => _loading;
  bool get noAccess => _noAccess;
  String? get error => _error;

  /// True when the list was cut at [pageSize] (more items match: refine the search).
  bool get mayHaveMore => _results.length >= pageSize;

  Future<void> search(String text) async {
    final q = text.trim();
    final gen = ++_gen;
    _query = q;
    if (q.isEmpty) {
      _results = [];
      _error = null;
      _loading = false;
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final rows = await QbizoApi.rows('itemSearch', {'q': q, 'limit': pageSize});
      if (gen != _gen) return; // a newer search was typed meanwhile
      _results = rows;
      _noAccess = false;
    } on QbizoNoAccess {
      if (gen != _gen) return;
      _noAccess = true;
    } on QbizoSignedOut {
      if (gen != _gen) return;
    } on QbizoFailed catch (e) {
      if (gen != _gen) return;
      _error = e.message;
    } catch (_) {
      if (gen != _gen) return;
      _error = 'Could not reach the server. Try again.';
    }
    _loading = false;
    notifyListeners();
  }

  /// All details of one item: the "itemDetail" result sets in order
  /// (item, warehouses, batches, prices, barcodes, monthly sales, movements).
  static Future<List<List<QbizoRow>>> detail(int itemId) => QbizoApi.report('itemDetail', {'id': itemId});

  void clear() {
    _gen++;
    _query = '';
    _results = [];
    _error = null;
    _noAccess = false;
    _loading = false;
    notifyListeners();
  }
}
