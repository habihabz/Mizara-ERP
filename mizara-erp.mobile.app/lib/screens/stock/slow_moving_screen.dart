import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../items/item_detail_screen.dart';

/// Slow-moving items (Qbizo report "slowMoving"; same as the web Offline ERP > Slow-moving Items): items in stock that
/// sell slower than N days of stock at the pace of the last M days, or not at all — stock and its cost, sales per day,
/// days the stock lasts, days since the last sale. Items, or grouped by supplier / group / brand. Opened from Stock
/// Ageing and the Purchase Dashboard.
class SlowMovingScreen extends StatefulWidget {
  const SlowMovingScreen({super.key});

  @override
  State<SlowMovingScreen> createState() => _SlowMovingScreenState();
}

enum _View { items, supplier, group, brand }

class _Group {
  final String name;
  int items = 0, never = 0, stopped = 0;
  double stock = 0, stockValue = 0;
  _Group(this.name);
}

class _SlowMovingScreenState extends State<SlowMovingScreen> {
  static const _statuses = ['Never sold', 'Stopped selling', 'Very slow', 'Slow'];

  int _days = 60;
  int _cover = 90;
  int _within = 30;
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
      final sets = await QbizoApi.report('slowMoving', {'days': _days, 'cover': _cover, 'within': _within});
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
          '${r['item']} ${r['code']} ${r['supplier']} ${r['item_group']} ${r['brand']}'.toLowerCase().contains(q);
    }).toList();
  }

  String _groupName(QbizoRow r) {
    final v = Fmt.str(_view == _View.supplier ? r['supplier'] : _view == _View.group ? r['item_group'] : r['brand']).trim();
    return v.isNotEmpty ? v : (_view == _View.brand ? 'GENERAL' : _view == _View.group ? 'No group' : 'Unknown');
  }

  List<_Group> _groups(List<QbizoRow> rows) {
    final map = <String, _Group>{};
    for (final r in rows) {
      final n = _groupName(r);
      final g = map.putIfAbsent(n.toUpperCase(), () => _Group(n));
      g.items++;
      final s = Fmt.str(r['status']);
      if (s == 'Never sold') g.never++;
      if (s == 'Stopped selling') g.stopped++;
      g.stock += Fmt.toDouble(r['stock']);
      g.stockValue += Fmt.toDouble(r['stock_value']);
    }
    return map.values.toList()..sort((a, b) => b.stockValue.compareTo(a.stockValue));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final value = rows.fold<double>(0, (t, r) => t + Fmt.toDouble(r['stock_value']));
    final mrp = rows.fold<double>(0, (t, r) => t + Fmt.toDouble(r['sell_value']));
    int count(String s) => _rows.where((r) => Fmt.str(r['status']) == s).length;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Slow-moving Items'),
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
            InkWell(
              onTap: _settings,
              child: Text(
                'Sales pace of the last $_days days · slow when stock lasts over $_cover days · '
                '${_within > 0 ? 'items newer than $_within days left out' : 'all items'}  (change)',
                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),
            ),
            const SizedBox(height: 10),
            if (_loading && _rows.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
              )
            else ...[
              _summary(value, mrp, rows.length, count('Never sold'), count('Stopped selling')),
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
                  hintText: 'Search item, code, group, brand or supplier',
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
              Wrap(spacing: 8, children: [
                for (final s in ['All', ..._statuses])
                  if (s == 'All' || _rows.any((r) => Fmt.str(r['status']) == s))
                    ChoiceChip(label: Text(s), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
              ]),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _rows.isEmpty ? 'No slow-moving items: all stock sells within $_cover days.' : 'No item matches the filter.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.textSecondary),
                  ),
                )
              else if (_view == _View.items)
                for (final r in rows.take(200)) _item(r)
              else
                for (final g in _groups(rows)) _group(g),
              const SizedBox(height: 10),
              Text(
                'Stock outside the Damage warehouse, valued at the latest purchase cost. Sales per day are counted from the '
                'item\'s first purchase when it is newer than $_days days. Very slow = stock lasts more than ${_cover * 2} days; '
                'stopped selling = sold before, nothing in the last $_days days.',
                style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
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

  Widget _summary(double value, double mrp, int items, int never, int stopped) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF7C2D12), Color(0xFF9A3412)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Slow stock value', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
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
          '$items items · ${Fmt.money(mrp, compact: true)} at MRP · $never never sold · $stopped stopped selling',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _item(QbizoRow r) {
    final status = Fmt.str(r['status']);
    final color = status == 'Never sold'
        ? AppTheme.danger
        : status == 'Slow'
            ? AppTheme.info
            : AppTheme.warning;
    final canOpen = context.read<AuthProvider>().can('items') && Fmt.toInt(r['item_id']) > 0;
    final cover = r['days_cover'];
    final unit = Fmt.str(r['unit']);
    final lastSale = Fmt.str(r['last_sale']);
    Widget fact(String label, String value, {bool bold = false}) => RichText(
      text: TextSpan(
        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        children: [
          TextSpan(text: '$label '),
          TextSpan(
            text: value,
            style: TextStyle(fontSize: 12, color: AppTheme.textPrimary, fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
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
                  fact('Stock', '${Fmt.qty(r['stock'])} $unit'.trim()),
                  fact('Sold', '${Fmt.qty(r['sold'])} in ${Fmt.toInt(r['pace_days'])} d'),
                  fact('Lasts', cover == null ? 'no sales' : '${Fmt.qty(cover)} days', bold: true),
                  fact('Idle', '${Fmt.toInt(r['idle_days'])} d'),
                  fact('Value', Fmt.money(r['stock_value']), bold: true),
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
                  '${g.items} items${g.never > 0 ? ' · ${g.never} never sold' : ''}${g.stopped > 0 ? ' · ${g.stopped} stopped' : ''} · ${Fmt.qty(g.stock)} pcs',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(Fmt.money(g.stockValue, compact: true),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.warning)),
          const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
        ],
      ),
    ),
  );

  Future<void> _settings() async {
    var days = _days, cover = _cover, within = _within;
    Widget chips(int value, List<int> options, String Function(int) label, void Function(int) pick) => Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [for (final o in options) ChoiceChip(label: Text(label(o)), selected: value == o, onSelected: (_) => pick(o))],
    );
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Sales pace of the last', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              chips(days, const [30, 60, 90, 180, 365], (o) => '$o days', (o) => set(() => days = o)),
              const SizedBox(height: 14),
              const Text('Slow when stock lasts over', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              chips(cover, const [30, 60, 90, 120, 180, 365], (o) => '$o days', (o) => set(() => cover = o)),
              const SizedBox(height: 14),
              const Text('Leave out items newer than', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              chips(within, const [0, 15, 30, 45, 60, 90], (o) => o == 0 ? 'none' : '$o days', (o) => set(() => within = o)),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply')),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    _days = days;
    _cover = cover;
    _within = within;
    await _load();
  }
}
