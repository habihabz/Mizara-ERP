import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../items/item_detail_screen.dart';

/// Over-purchased items (Qbizo report "overPurchase"; same as the web Offline ERP > Over-purchased Items): items bought in
/// a period that hold more stock than N days of sales at the pace of the last M days — excess pieces and their cost,
/// sell-through, days the stock lasts. Items, or grouped by supplier / group / brand. Opened from the Purchase Dashboard.
class OverPurchaseScreen extends StatefulWidget {
  const OverPurchaseScreen({super.key});

  @override
  State<OverPurchaseScreen> createState() => _OverPurchaseScreenState();
}

enum _Period { thisMonth, lastMonth, months3, months6, thisYear }

enum _View { items, supplier, group, brand }

extension on _Period {
  String get label => switch (this) {
    _Period.thisMonth => 'This month',
    _Period.lastMonth => 'Last month',
    _Period.months3 => 'Last 3 months',
    _Period.months6 => 'Last 6 months',
    _Period.thisYear => 'This year',
  };

  DateTimeRange range(DateTime now) {
    final t = DateTime(now.year, now.month, now.day);
    return switch (this) {
      _Period.thisMonth => DateTimeRange(start: DateTime(t.year, t.month, 1), end: t),
      _Period.lastMonth => DateTimeRange(start: DateTime(t.year, t.month - 1, 1), end: DateTime(t.year, t.month, 0)),
      _Period.months3 => DateTimeRange(start: DateTime(t.year, t.month - 3, t.day + 1), end: t),
      _Period.months6 => DateTimeRange(start: DateTime(t.year, t.month - 6, t.day + 1), end: t),
      _Period.thisYear => DateTimeRange(start: DateTime(t.year, 1, 1), end: t),
    };
  }
}

class _Group {
  final String name;
  int items = 0, notSold = 0;
  double stockValue = 0, excessQty = 0, excessValue = 0;
  _Group(this.name);
}

class _OverPurchaseScreenState extends State<OverPurchaseScreen> {
  static final DateFormat _day = DateFormat('dd MMM yyyy');

  _Period _period = _Period.months3;
  int _days = 30;
  int _cover = 60;
  String _status = 'All';
  String _q = '';
  _View _view = _View.items;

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
      final r = _period.range(DateTime.now());
      final sets = await QbizoApi.report('overPurchase', {
        'from': Fmt.apiDate(r.start),
        'to': Fmt.apiDate(r.end),
        'days': _days,
        'cover': _cover,
      });
      _rows = sets.isNotEmpty ? sets[0] : [];
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs the Purchase Dashboard screen).';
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
      if (Fmt.str(r['status']) == 'Not sold') g.notSold++;
      g.stockValue += Fmt.toDouble(r['stock_value']);
      g.excessQty += Fmt.toDouble(r['excess_qty']);
      g.excessValue += Fmt.toDouble(r['excess_value']);
    }
    return map.values.toList()..sort((a, b) => b.excessValue.compareTo(a.excessValue));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final excess = rows.fold<double>(0, (t, r) => t + Fmt.toDouble(r['excess_value']));
    final stock = rows.fold<double>(0, (t, r) => t + Fmt.toDouble(r['stock_value']));
    final notSold = _rows.where((r) => Fmt.str(r['status']) == 'Not sold').length;
    final range = _period.range(DateTime.now());

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Over-purchased Items'),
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
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final p in _Period.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(p.label),
                        selected: _period == p,
                        showCheckmark: false,
                        selectedColor: AppTheme.primary.withValues(alpha: 0.14),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _period == p ? AppTheme.primary : AppTheme.textSecondary,
                        ),
                        side: BorderSide(color: _period == p ? AppTheme.primary : AppTheme.border),
                        onSelected: (_) {
                          _period = p;
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Bought ${_day.format(range.start)} – ${_day.format(range.end)} · sales pace of the last $_days days · enough stock = $_cover days',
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
            else ...[
              _summary(excess, rows.length, stock, notSold),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _tab('Items', Icons.list_rounded, _View.items),
                _tab('Supplier', Icons.local_shipping_outlined, _View.supplier),
                _tab('Group', Icons.account_tree_outlined, _View.group),
                _tab('Brand', Icons.sell_outlined, _View.brand),
              ]),
              const SizedBox(height: 10),
              TextField(
                decoration: InputDecoration(
                  hintText: 'Search item, code, group, brand or supplier',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final s in const ['All', 'Not sold', 'No recent sales', 'Heavily over', 'Over'])
                  if (s == 'All' || _rows.any((r) => Fmt.str(r['status']) == s))
                    ChoiceChip(label: Text(s), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
              ]),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _rows.isEmpty
                        ? 'Nothing over-purchased: everything bought in this period sells within $_cover days.'
                        : 'No item matches the filter.',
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
                'Excess = stock − sales per day × $_cover days (all of the stock when nothing sold), valued at the average cost '
                'on the purchase bills of the period. Heavily over = stock lasts more than ${_cover * 3} days.',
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

  Widget _summary(double excess, int items, double stock, int notSold) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF0F766E), Color(0xFF115E59)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Excess stock value', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Fmt.money(excess, compact: true),
            style: const TextStyle(color: Color(0xFFE8CF9F), fontSize: 28, fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '$items items · their stock ${Fmt.money(stock, compact: true)} · $notSold not sold at all',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _item(QbizoRow r) {
    final status = Fmt.str(r['status']);
    final color = status == 'Not sold'
        ? AppTheme.danger
        : status == 'Over'
            ? AppTheme.info
            : AppTheme.warning;
    final canOpen = context.read<AuthProvider>().can('items') && Fmt.toInt(r['item_id']) > 0;
    final cover = r['days_cover'];
    final unit = Fmt.str(r['unit']);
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
                  fact('Bought', '${Fmt.qty(r['bought'])} $unit'.trim()),
                  fact('Sold', '${Fmt.qty(r['sold_since'])}${r['sell_through'] == null ? '' : ' (${Fmt.toDouble(r['sell_through']).toStringAsFixed(0)}%)'}'),
                  fact('Stock', '${Fmt.qty(r['stock'])} $unit'.trim()),
                  fact('Lasts', cover == null ? 'no sales' : '${Fmt.qty(cover)} days'),
                  fact('Excess', Fmt.qty(r['excess_qty']), bold: true),
                  fact('Value', Fmt.money(r['excess_value']), bold: true),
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
                  '${g.items} items${g.notSold > 0 ? ' · ${g.notSold} not sold' : ''} · ${Fmt.qty(g.excessQty)} pcs excess · stock ${Fmt.money(g.stockValue, compact: true)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(Fmt.money(g.excessValue, compact: true),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.warning)),
          const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
        ],
      ),
    ),
  );

  Future<void> _settings() async {
    var days = _days, cover = _cover;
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
              Wrap(spacing: 8, children: [
                for (final o in const [14, 30, 60, 90])
                  ChoiceChip(label: Text('$o days'), selected: days == o, onSelected: (_) => set(() => days = o)),
              ]),
              const SizedBox(height: 14),
              const Text('Enough stock for', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final o in const [30, 45, 60, 90, 120, 180])
                  ChoiceChip(label: Text('$o days'), selected: cover == o, onSelected: (_) => set(() => cover = o)),
              ]),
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
    await _load();
  }
}
