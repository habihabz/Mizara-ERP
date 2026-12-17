import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../items/item_detail_screen.dart';

/// One supplier's share of the reorder list.
class ReorderGroup {
  final int supplierId;
  final String supplier;
  final String phone;
  final List<QbizoRow> items;
  ReorderGroup(this.supplierId, this.supplier, this.phone, this.items);

  int get outOfStock => items.where((i) => Fmt.str(i['status']) == 'Out of stock').length;
  double get amount => items.fold(0.0, (s, i) => s + ReorderGroup.qtyFor(i) * Fmt.toDouble(i['rate']));
  double get saving => items.fold(0.0, (s, i) => s + ReorderGroup.qtyFor(i) * Fmt.toDouble(i['saving_per_unit']));

  /// Quantity to order: the suggestion from the sales pace; for items with no sales in the period, the quantity
  /// last bought from this supplier (so the list still says something useful).
  static double qtyFor(QbizoRow i) =>
      i['suggested_qty'] != null ? Fmt.toDouble(i['suggested_qty']) : Fmt.toDouble(i['last_qty_here']);

  /// Rows (already ordered by supplier on the server) → groups, most urgent supplier first.
  static List<ReorderGroup> build(List<QbizoRow> rows) {
    final map = <int, ReorderGroup>{};
    for (final r in rows) {
      final id = Fmt.toInt(r['supplier_id']);
      map.putIfAbsent(id, () => ReorderGroup(id, Fmt.str(r['supplier']), Fmt.str(r['phone']), [])).items.add(r);
    }
    final list = map.values.toList()
      ..sort((a, b) {
        final c = b.outOfStock.compareTo(a.outOfStock);
        return c != 0 ? c : b.items.length.compareTo(a.items.length);
      });
    return list;
  }

  /// Plain-text order for WhatsApp / copying.
  String orderText(String unitFallback) {
    final b = StringBuffer('Order for $supplier\n');
    for (final i in items) {
      final unit = Fmt.str(i['unit']).isEmpty ? unitFallback : Fmt.str(i['unit']);
      b.writeln('• ${Fmt.str(i['item']).trim()} (${Fmt.str(i['code'])}) — ${Fmt.qty(qtyFor(i))} $unit');
    }
    return b.toString().trimRight();
  }
}

/// Reorder by supplier (Qbizo "supplierReorder"): items out of stock or running out at the current sales pace,
/// each under the supplier with the lowest price on its latest bill, with the quantity to order.
class SupplierReorderScreen extends StatefulWidget {
  const SupplierReorderScreen({super.key});

  @override
  State<SupplierReorderScreen> createState() => _SupplierReorderScreenState();
}

class _SupplierReorderScreenState extends State<SupplierReorderScreen> {
  int _days = 30; // sales averaged over
  int _within = 15; // flag items running out within
  int _cover = 30; // order enough for
  String _status = 'All';
  String _q = '';

  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _rows = await QbizoApi.rows('supplierReorder', {'days': _days, 'within': _within, 'cover': _cover});
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs an Offline ERP menu).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  List<QbizoRow> get _filtered {
    final q = _q.trim().toLowerCase();
    return _rows.where((r) {
      if (_status != 'All' && Fmt.str(r['status']) != _status) return false;
      if (q.isEmpty) return true;
      return '${r['item']} ${r['code']} ${r['supplier']} ${r['category']}'.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final groups = ReorderGroup.build(_filtered);
    final items = groups.fold(0, (s, g) => s + g.items.length);
    final amount = groups.fold(0.0, (s, g) => s + g.amount);
    final out = groups.fold(0, (s, g) => s + g.outOfStock);

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Reorder by Supplier'),
        actions: [
          IconButton(tooltip: 'Settings', icon: const Icon(Icons.tune_rounded), onPressed: _settings),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextField(
              decoration: InputDecoration(
                hintText: 'Search item, code or supplier',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final s in const ['All', 'Out of stock', 'Running out', 'Below re-order level'])
                  if (s == 'All' || _rows.any((r) => Fmt.str(r['status']) == s))
                    ChoiceChip(label: Text(s), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Sales of the last $_days days · running out within $_within days · order for $_cover days',
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 10),
            if (_loading && _rows.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
              )
            else if (groups.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text('Nothing to reorder. Every item has enough stock for now.',
                    textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
              )
            else ...[
              _summary(items, groups.length, out, amount),
              const SizedBox(height: 12),
              for (final g in groups) _group(g),
            ],
          ],
        ),
      ),
    );
  }

  Widget _summary(int items, int suppliers, int out, double amount) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$items items · $suppliers suppliers',
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                  Text('$out out of stock · ${items - out} running low',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('Order value', style: TextStyle(color: Colors.white70, fontSize: 11)),
                Text(Fmt.money(amount, compact: true),
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              ],
            ),
          ],
        ),
      );

  Widget _group(ReorderGroup g) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppTheme.border)),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: g.outOfStock > 0 && g.items.length <= 6,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        title: Text(g.supplier, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        subtitle: Text(
          [
            '${g.items.length} ${g.items.length == 1 ? 'item' : 'items'}',
            if (g.outOfStock > 0) '${g.outOfStock} out of stock',
            'about ${Fmt.money(g.amount, compact: true)}',
          ].join(' · '),
          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        ),
        children: [
          for (final i in g.items) _item(i),
          Row(
            children: [
              if (g.phone.isNotEmpty)
                TextButton.icon(
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: g.phone.replaceAll(RegExp(r'[^0-9+]'), ''))),
                  icon: const Icon(Icons.call_rounded, size: 16),
                  label: const Text('Call'),
                ),
              const Spacer(),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: g.orderText('pcs')));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Order list for ${g.supplier} copied'),
                    behavior: SnackBarBehavior.floating,
                  ));
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy order'),
              ),
              if (g.phone.isNotEmpty)
                TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('https://wa.me/${_waNumber(g.phone)}?text=${Uri.encodeComponent(g.orderText('pcs'))}'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.chat_rounded, size: 16),
                  label: const Text('WhatsApp'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _item(QbizoRow i) {
    final status = Fmt.str(i['status']);
    final color = status == 'Out of stock'
        ? AppTheme.danger
        : status == 'Running out'
            ? AppTheme.warning
            : AppTheme.info;
    final unit = Fmt.str(i['unit']);
    final qty = ReorderGroup.qtyFor(i);
    final noSales = i['suggested_qty'] == null;
    final saving = Fmt.toDouble(i['saving_per_unit']);
    final suppliers = Fmt.toInt(i['suppliers']);

    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(i['item_id']), title: Fmt.str(i['item']))),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Fmt.str(i['item']).trim(),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                      Text('${Fmt.str(i['code'])}${Fmt.str(i['category']).isEmpty ? '' : ' · ${Fmt.str(i['category'])}'}',
                          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                  child: Text(status, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _fact('Stock', '${Fmt.qty(i['stock'])} $unit'.trim()),
                _fact('Sells', noSales ? 'none in $_days d' : '${Fmt.qty(i['avg_daily'])}/day'),
                if (i['days_left'] != null && Fmt.toDouble(i['stock']) > 0) _fact('Lasts', '${Fmt.qty(i['days_left'])} days'),
                _fact(noSales ? 'Last bought' : 'Order', '${Fmt.qty(qty)} $unit'.trim(), bold: true),
                _fact('Rate', Fmt.money(i['rate'])),
                _fact('Amount', Fmt.money(qty * Fmt.toDouble(i['rate'])), bold: true),
              ],
            ),
            if (suppliers > 1)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  saving > 0
                      ? 'Cheapest of $suppliers suppliers. Last bought from ${Fmt.str(i['last_supplier'])} at '
                          '${Fmt.money(i['last_rate'])} — saves ${Fmt.money(saving)} each.'
                      : 'Cheapest of $suppliers suppliers.',
                  style: TextStyle(fontSize: 11, color: saving > 0 ? AppTheme.success : AppTheme.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _fact(String label, String value, {bool bold = false}) => RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
          children: [
            TextSpan(text: '$label '),
            TextSpan(
              text: value,
              style: TextStyle(
                  fontSize: 12, color: AppTheme.textPrimary, fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
            ),
          ],
        ),
      );

  /// Indian numbers without a country code get 91.
  static String _waNumber(String phone) {
    final d = phone.replaceAll(RegExp(r'[^0-9]'), '');
    return d.length == 10 ? '91$d' : d;
  }

  Future<void> _settings() async {
    int days = _days, within = _within, cover = _cover;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget choice(String title, int value, List<int> options, ValueChanged<int> onPick) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      for (final o in options)
                        ChoiceChip(label: Text('$o days'), selected: value == o, onSelected: (_) => set(() => onPick(o))),
                    ]),
                  ],
                ),
              );
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Reorder settings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                choice('Average sales over the last', days, const [14, 30, 60, 90], (v) => days = v),
                choice('Show items running out within', within, const [7, 15, 30], (v) => within = v),
                choice('Order enough stock for', cover, const [15, 30, 45, 60], (v) => cover = v),
                ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply')),
              ],
            ),
          );
        },
      ),
    );
    if (ok == true) {
      setState(() {
        _days = days;
        _within = within;
        _cover = cover;
      });
      _load();
    }
  }
}
