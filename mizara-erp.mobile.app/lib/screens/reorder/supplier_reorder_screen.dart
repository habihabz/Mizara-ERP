import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../items/item_detail_screen.dart';

/// How the item list is grouped: by cheapest supplier, item group or brand.
enum ReorderBy { supplier, group, brand }

/// One supplier's (or item group's / brand's) share of the reorder list.
class ReorderGroup {
  final String key;
  final String supplier; // panel title: the supplier, group or brand name
  final String phone;
  final List<QbizoRow> items;
  final ReorderBy by;
  ReorderGroup(this.key, this.supplier, this.phone, this.items, [this.by = ReorderBy.supplier]);

  int get outOfStock => items.where((i) => Fmt.str(i['status']) == 'Out of stock').length;
  double get amount => items.fold(0.0, (s, i) => s + ReorderGroup.qtyFor(i) * Fmt.toDouble(i['rate']));
  double get saving => items.fold(0.0, (s, i) => s + ReorderGroup.qtyFor(i) * Fmt.toDouble(i['saving_per_unit']));

  /// Quantity to order: the suggestion from the sales pace; for items with no sales in the period, the quantity
  /// last bought from this supplier (so the list still says something useful).
  static double qtyFor(QbizoRow i) =>
      i['suggested_qty'] != null ? Fmt.toDouble(i['suggested_qty']) : Fmt.toDouble(i['last_qty_here']);

  static String nameFor(QbizoRow r, ReorderBy by) {
    switch (by) {
      case ReorderBy.group:
        final g = Fmt.str(r['item_group']).trim();
        return g.isEmpty ? 'No group' : g;
      case ReorderBy.brand:
        final b = Fmt.str(r['brand']).trim();
        return b.isEmpty ? 'GENERAL' : b;
      case ReorderBy.supplier:
        return Fmt.str(r['supplier']);
    }
  }

  /// Rows → one group per supplier, item group or brand, most out-of-stock first.
  static List<ReorderGroup> build(List<QbizoRow> rows, [ReorderBy by = ReorderBy.supplier]) {
    final map = <String, ReorderGroup>{};
    for (final r in rows) {
      final name = nameFor(r, by);
      final key = by == ReorderBy.supplier ? 'S${Fmt.toInt(r['supplier_id'])}' : name.toUpperCase();
      map.putIfAbsent(key, () => ReorderGroup(key, name, by == ReorderBy.supplier ? Fmt.str(r['phone']) : '', [], by)).items.add(r);
    }
    final list = map.values.toList()
      ..sort((a, b) {
        final c = b.outOfStock.compareTo(a.outOfStock);
        if (c != 0) return c;
        final n = b.items.length.compareTo(a.items.length);
        return n != 0 ? n : a.supplier.compareTo(b.supplier);
      });
    return list;
  }

  /// Plain-text order for WhatsApp / copying.
  String orderText(String unitFallback) {
    final bySupplier = by == ReorderBy.supplier;
    final b = StringBuffer(bySupplier ? 'Order for $supplier\n' : 'To reorder — $supplier\n');
    for (final i in items) {
      final unit = Fmt.str(i['unit']).isEmpty ? unitFallback : Fmt.str(i['unit']);
      b.writeln('• ${Fmt.str(i['item']).trim()} (${Fmt.str(i['code'])}) — ${Fmt.qty(qtyFor(i))} $unit'
          '${bySupplier ? '' : ' · ${Fmt.str(i['supplier']).trim()}'}');
    }
    return b.toString().trimRight();
  }
}

/// Reorder by supplier (Qbizo "supplierReorder"): items out of stock or running out at the current sales pace,
/// each under the supplier with the lowest price on its latest bill, with the quantity to order. Tabs Supplier / Group /
/// Brand regroup the same items by cheapest supplier, item group or brand.
/// "Design series" (sets 2 and 3): numbered designs such as SS NECKLACE 1, 2, 3 counted together; one-off designs
/// (bought on one bill) are not in the item list.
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
  List<QbizoRow> _series = [];
  List<QbizoRow> _designs = [];
  bool _showSeries = false;
  ReorderBy _by = ReorderBy.supplier;
  bool _allSeries = true; // complete list by default; "Need buying" narrows it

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
      final sets = await QbizoApi.report('supplierReorder', {'days': _days, 'within': _within, 'cover': _cover});
      _rows = sets.isNotEmpty ? sets[0] : [];
      _series = sets.length > 1 ? sets[1] : [];
      _designs = sets.length > 2 ? sets[2] : [];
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
      return '${r['item']} ${r['code']} ${r['supplier']} ${r['category']} ${r['item_group']} ${r['brand']}'.toLowerCase().contains(q);
    }).toList();
  }

  List<QbizoRow> get _seriesFiltered {
    final q = _q.trim().toLowerCase();
    return _series.where((s) {
      if (!_allSeries && Fmt.str(s['status']).isEmpty) return false;
      return q.isEmpty || '${s['series']} ${s['category']} ${s['supplier']}'.toLowerCase().contains(q);
    }).toList();
  }

  int get _seriesNeed => _series.where((s) => Fmt.str(s['status']).isNotEmpty).length;

  @override
  Widget build(BuildContext context) {
    final groups = ReorderGroup.build(_filtered, _by);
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
            // Tabs: Supplier · Group · Brand (same items, grouped differently) · Design series; wraps on small screens.
            Wrap(spacing: 6, runSpacing: 6, children: [
              _tab('Supplier', Icons.local_shipping_outlined, !_showSeries && _by == ReorderBy.supplier,
                  () => setState(() { _showSeries = false; _by = ReorderBy.supplier; })),
              _tab('Group', Icons.account_tree_outlined, !_showSeries && _by == ReorderBy.group,
                  () => setState(() { _showSeries = false; _by = ReorderBy.group; })),
              _tab('Brand', Icons.sell_outlined, !_showSeries && _by == ReorderBy.brand,
                  () => setState(() { _showSeries = false; _by = ReorderBy.brand; })),
              _tab(_seriesNeed > 0 ? 'Design series ($_seriesNeed)' : 'Design series', Icons.grid_view_rounded, _showSeries,
                  () => setState(() => _showSeries = true)),
            ]),
            const SizedBox(height: 10),
            TextField(
              decoration: InputDecoration(
                hintText: _showSeries ? 'Search series or supplier' : 'Search item, code, group, brand or supplier',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            if (_showSeries)
              Wrap(spacing: 8, children: [
                ChoiceChip(label: const Text('All series'), selected: _allSeries, onSelected: (_) => setState(() => _allSeries = true)),
                ChoiceChip(label: const Text('Need buying'), selected: !_allSeries, onSelected: (_) => setState(() => _allSeries = false)),
              ])
            else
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
            else if (_showSeries)
              ..._seriesList()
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

  List<Widget> _seriesList() {
    final list = _seriesFiltered;
    if (list.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
              _series.isEmpty ? 'No numbered design series found.' : 'No series needs buying now. Choose "All series" to see every one.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary)),
        ),
      ];
    }
    return [
      const Text('Items with the same name and a number (SS NECKLACE 1, 2, 3 …). One-off designs bought once are counted here, '
          'not in the item list. Tap a series to see its designs.',
          style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
      const SizedBox(height: 8),
      for (final s in list) _seriesCard(s),
    ];
  }

  Widget _seriesCard(QbizoRow s) {
    final status = Fmt.str(s['status']);
    final color = status == 'Out of stock'
        ? AppTheme.danger
        : status == 'Running out'
            ? AppTheme.warning
            : status == 'Few left'
                ? AppTheme.info
                : AppTheme.success;
    final bought = Fmt.toDouble(s['bought']);
    final pct = bought > 0 ? (Fmt.toDouble(s['sold_all']) * 100 / bought).round() : 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppTheme.border)),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _showDesigns(s),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(Fmt.str(s['series']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                    Text(
                        [Fmt.str(s['category']), if (Fmt.str(s['supplier']).isNotEmpty) Fmt.str(s['supplier'])]
                            .where((x) => x.isNotEmpty)
                            .join(' · '),
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                  ]),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                  child: Text(status.isEmpty ? 'OK' : status, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
                ),
              ]),
              const SizedBox(height: 6),
              Wrap(spacing: 12, runSpacing: 4, children: [
                _fact('Designs', '${Fmt.toInt(s['designs_in_stock'])} / ${Fmt.toInt(s['designs'])}'),
                _fact('Bought', Fmt.qty(s['bought'])),
                _fact('Sold', '${Fmt.qty(s['sold_all'])} ($pct%)'),
                _fact('In stock', Fmt.qty(s['stock']), bold: true),
                _fact('Sold in $_days d', Fmt.qty(s['sold'])),
                if (s['days_left'] != null && Fmt.toDouble(s['stock']) > 0) _fact('Lasts', '${Fmt.qty(s['days_left'])} days'),
                if (s['suggested_qty'] != null) _fact('Buy', '${Fmt.qty(s['suggested_qty'])} pcs', bold: true),
                if (s['avg_rate'] != null) _fact('Avg cost', Fmt.money(s['avg_rate'])),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  void _showDesigns(QbizoRow s) {
    final list = _designs.where((d) => Fmt.str(d['series']) == Fmt.str(s['series'])).toList();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Fmt.str(s['series']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              Text(
                  '${Fmt.toInt(s['designs_in_stock'])} of ${Fmt.toInt(s['designs'])} designs in stock · ${Fmt.qty(s['stock'])} pcs left · '
                  '${Fmt.qty(s['sold_all'])} sold of ${Fmt.qty(s['bought'])}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              controller: scroll,
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final d = list[i];
                final stock = Fmt.toDouble(d['stock']);
                return ListTile(
                  dense: true,
                  title: Text(Fmt.str(d['item']).trim(),
                      style: TextStyle(fontWeight: FontWeight.w600, color: stock > 0 ? AppTheme.textPrimary : AppTheme.textMuted)),
                  subtitle: Text(
                      'Bought ${Fmt.qty(d['bought'])} · sold ${Fmt.qty(d['sold_all'])}'
                      '${Fmt.toInt(d['oneoff']) == 1 ? ' · one-off' : ''}',
                      style: const TextStyle(fontSize: 11)),
                  trailing: stock > 0
                      ? Text('${Fmt.qty(stock)} left', style: const TextStyle(fontWeight: FontWeight.w800))
                      : const Text('sold out', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w700, fontSize: 12)),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(context,
                        MaterialPageRoute(builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(d['item_id']), title: Fmt.str(d['item']))));
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tab(String label, IconData icon, bool selected, VoidCallback onTap) => ChoiceChip(
        avatar: Icon(icon, size: 16, color: selected ? Colors.white : AppTheme.textSecondary),
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        selectedColor: AppTheme.primary,
        labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppTheme.textPrimary),
        onSelected: (_) => onTap(),
      );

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
                  Text('$items items · $suppliers ${_by == ReorderBy.group ? 'groups' : _by == ReorderBy.brand ? 'brands' : 'suppliers'}',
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
      key: ValueKey(g.key),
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
                    content: Text('List for ${g.supplier} copied'),
                    behavior: SnackBarBehavior.floating,
                  ));
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(g.by == ReorderBy.supplier ? 'Copy order' : 'Copy list'),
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
                      Text(
                          [
                            Fmt.str(i['code']),
                            if (Fmt.str(i['category']).isNotEmpty) Fmt.str(i['category']),
                            if (_by != ReorderBy.group && Fmt.str(i['item_group']).isNotEmpty) Fmt.str(i['item_group']),
                            if (_by != ReorderBy.brand && Fmt.str(i['brand']).isNotEmpty && Fmt.str(i['brand']) != 'GENERAL') Fmt.str(i['brand']),
                            if (_by != ReorderBy.supplier && Fmt.str(i['supplier']).isNotEmpty) Fmt.str(i['supplier']),
                          ].join(' · '),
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
