import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../items/item_detail_screen.dart';

/// Negative stock (Qbizo report "negativeStock"; same as the web Offline ERP > Negative Stock): items with a warehouse /
/// batch stock row below zero — negative pieces and where, the item's total stock, short value at cost. Status: Never
/// purchased / Item negative (a purchase or stock entry is missing) / Batch / warehouse only (stock sits elsewhere).
/// Items, or grouped by supplier / group / brand. Opened from Stock Ageing and the Purchase Dashboard.
class NegativeStockScreen extends StatefulWidget {
  const NegativeStockScreen({super.key});

  @override
  State<NegativeStockScreen> createState() => _NegativeStockScreenState();
}

enum _View { items, supplier, group, brand }

class _Group {
  final String name;
  int items = 0, itemNeg = 0;
  double pieces = 0, value = 0;
  _Group(this.name);
}

class _NegativeStockScreenState extends State<NegativeStockScreen> {
  static const _statuses = ['Never purchased', 'Item negative', 'Batch / warehouse only'];

  String _status = 'All';
  String _q = '';
  _View _view = _View.items;
  final _search = TextEditingController();

  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sets = await QbizoApi.report('negativeStock', {});
      _rows = sets.isNotEmpty ? sets[0] : [];
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs the Stock Ageing or Purchase Dashboard screen).';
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
      return q.isEmpty ||
          '${r['item']} ${r['code']} ${r['supplier']} ${r['item_group']} ${r['brand']} ${r['warehouses']}'.toLowerCase().contains(q);
    }).toList();
  }

  String _groupName(QbizoRow r) {
    final v = Fmt.str(_view == _View.supplier ? r['supplier'] : _view == _View.group ? r['item_group'] : r['brand']).trim();
    return v.isNotEmpty ? v : (_view == _View.brand ? 'GENERAL' : _view == _View.group ? 'No group' : 'No purchase');
  }

  List<_Group> _groups(List<QbizoRow> rows) {
    final map = <String, _Group>{};
    for (final r in rows) {
      final n = _groupName(r);
      final g = map.putIfAbsent(n.toUpperCase(), () => _Group(n));
      g.items++;
      if (Fmt.str(r['status']) != 'Batch / warehouse only') g.itemNeg++;
      g.pieces += Fmt.toDouble(r['negative_qty']);
      g.value += Fmt.toDouble(r['short_value']);
    }
    return map.values.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final value = rows.fold<double>(0, (t, r) => t + Fmt.toDouble(r['short_value']));
    final pieces = rows.fold<double>(0, (t, r) => t + Fmt.toDouble(r['negative_qty']));
    int count(String s) => _rows.where((r) => Fmt.str(r['status']) == s).length;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Negative Stock'),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (_loading && _rows.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
              )
            else ...[
              _summary(value, pieces, rows.length, count('Item negative') + count('Never purchased'), count('Batch / warehouse only')),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _tab('Items', Icons.list_rounded, _View.items),
                _tab('Supplier', Icons.local_shipping_outlined, _View.supplier),
                _tab('Group', Icons.account_tree_outlined, _View.group),
                _tab('Brand', Icons.sell_outlined, _View.brand),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Search item, code, group, brand, supplier or warehouse',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () => setState(() {
                            _search.clear();
                            _q = '';
                          }),
                        ),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final s in ['All', ..._statuses])
                  if (s == 'All' || _rows.any((r) => Fmt.str(r['status']) == s))
                    ChoiceChip(label: Text(s), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
              ]),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _rows.isEmpty ? 'No negative stock: every warehouse and batch is at zero or above.' : 'No item matches the filter.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.textSecondary),
                  ),
                )
              else if (_view == _View.items)
                for (final r in rows.take(200)) _item(r)
              else
                for (final g in _groups(rows)) _group(g),
              const SizedBox(height: 10),
              const Text(
                'Item negative: the item\'s total stock is below zero — usually sold before the purchase was entered; enter the '
                'missing purchase or a stock adjustment. Batch / warehouse only: the item has stock elsewhere — move the stock. '
                'Short value = negative pieces × latest purchase cost.',
                style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tab(String label, IconData icon, _View v) => ChoiceChip(
    avatar: Icon(icon, size: 16, color: _view == v ? Colors.white : AppTheme.textSecondary),
    label: Text(label),
    selected: _view == v,
    showCheckmark: false,
    selectedColor: AppTheme.primary,
    labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _view == v ? Colors.white : AppTheme.textPrimary),
    onSelected: (_) => setState(() => _view = v),
  );

  Widget _summary(double value, double pieces, int items, int itemNeg, int batchOnly) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF991B1B), Color(0xFF7F1D1D)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Short value', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Fmt.money(value, compact: true),
            style: const TextStyle(color: Color(0xFFE8CF9F), fontSize: 28, fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '$items items · ${Fmt.qty(-pieces)} pcs below zero · $itemNeg item stock negative · $batchOnly batch / warehouse only',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _item(QbizoRow r) {
    final status = Fmt.str(r['status']);
    final color = status == 'Batch / warehouse only'
        ? AppTheme.info
        : status == 'Never purchased'
            ? AppTheme.danger
            : AppTheme.warning;
    final canOpen = context.read<AuthProvider>().can('items') && Fmt.toInt(r['item_id']) > 0;
    final unit = Fmt.str(r['unit']);
    final lastBuy = Fmt.str(r['last_buy']);
    final lastSale = Fmt.str(r['last_sale']);
    Widget fact(String label, String value, {bool bold = false, Color? color}) => RichText(
      text: TextSpan(
        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        children: [
          TextSpan(text: '$label '),
          TextSpan(
            text: value,
            style: TextStyle(fontSize: 12, color: color ?? AppTheme.textPrimary, fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
          ),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: canOpen
            ? () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(r['item_id']), title: Fmt.str(r['item']))),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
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
                        Text(Fmt.str(r['item']).trim(),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                        Text(
                          [
                            Fmt.str(r['code']),
                            if (Fmt.str(r['item_group']).isNotEmpty) Fmt.str(r['item_group']),
                            if (Fmt.str(r['brand']).isNotEmpty && Fmt.str(r['brand']) != 'GENERAL') Fmt.str(r['brand']),
                            if (Fmt.str(r['supplier']).isNotEmpty) Fmt.str(r['supplier']),
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                        ),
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
                  fact('Negative', '${Fmt.qty(r['negative_qty'])} $unit'.trim(), bold: true, color: AppTheme.danger),
                  fact('Item stock', Fmt.qty(r['stock'])),
                  fact('Value', Fmt.money(r['short_value']), bold: true),
                  if (Fmt.str(r['warehouses']).isNotEmpty) fact('In', Fmt.str(r['warehouses'])),
                  fact('Bought', Fmt.qty(r['bought_total'])),
                  fact('Sold', Fmt.qty(r['sold_total'])),
                  fact('Last bought', lastBuy.isEmpty ? 'never' : Fmt.day(lastBuy)),
                  fact('Last sold', lastSale.isEmpty ? 'never' : Fmt.day(lastSale)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _group(_Group g) => InkWell(
    onTap: () => setState(() {
      _q = g.name;
      _search.text = g.name;
      _view = _View.items;
    }),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                Text(
                  '${g.items} items${g.itemNeg > 0 ? ' · ${g.itemNeg} item stock negative' : ''} · ${Fmt.qty(-g.pieces)} pcs below zero',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(Fmt.money(g.value, compact: true),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.danger)),
          const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
        ],
      ),
    ),
  );
}
