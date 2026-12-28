import 'package:flutter/material.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../items/item_detail_screen.dart';
import 'dead_stock_screen.dart';
import 'negative_stock_screen.dart';
import 'slow_moving_screen.dart';

/// An ageing-days choice: only pieces [min]..[max] days old (null = no limit).
class AgeDays {
  final String label;
  final int? min;
  final int? max;
  const AgeDays(this.label, [this.min, this.max]);

  static const options = [
    AgeDays('Any age'),
    AgeDays('0–30 days', 0, 30),
    AgeDays('31–60 days', 31, 60),
    AgeDays('61–90 days', 61, 90),
    AgeDays('91–180 days', 91, 180),
    AgeDays('Over 60 days', 61),
    AgeDays('Over 90 days', 91),
    AgeDays('Over 180 days', 181),
    AgeDays('Over 1 year', 366),
  ];
}

/// Filters sent to the Qbizo "ageing" report (same as the web Stock Ageing page): the day the stock came in
/// (null = all stock in hand) and the ageing days.
class AgeingQuery {
  final DateTime? from;
  final DateTime? to;
  final AgeDays age;
  const AgeingQuery({this.from, this.to, this.age = const AgeDays('Any age')});

  Map<String, dynamic> get params => {
    if (from != null) 'from': Fmt.apiDate(from!),
    if (to != null) 'to': Fmt.apiDate(to!),
    if (age.min != null && age.min! > 0) 'minAge': age.min,
    if (age.max != null) 'maxAge': age.max,
  };

  /// Rows of one category ('' = all), oldest stock first.
  static List<QbizoRow> filter(List<QbizoRow> rows, String category, String search) {
    final q = search.trim().toLowerCase();
    final list = rows.where((r) {
      if (category.isNotEmpty && catOf(r) != category) return false;
      return q.isEmpty || '${r['item']} ${r['code']} ${r['item_group']}'.toLowerCase().contains(q);
    }).toList()..sort((a, b) => Fmt.toInt(b['max_age']).compareTo(Fmt.toInt(a['max_age'])));
    return list;
  }

  static String catOf(QbizoRow r) => Fmt.str(r['category']).isEmpty ? 'Other' : Fmt.str(r['category']);
}

/// Stock Ageing (Qbizo "ageing"): stock in hand by how long it has been in the shop (FIFO), filtered by the day it
/// came in, category and ageing days. Same report as Offline ERP > Stock Ageing on the web.
class StockAgeingScreen extends StatefulWidget {
  const StockAgeingScreen({super.key});

  @override
  State<StockAgeingScreen> createState() => _StockAgeingScreenState();
}

class _StockAgeingScreenState extends State<StockAgeingScreen> {
  String _period = 'All stock';
  DateTimeRange? _custom;
  AgeDays _age = AgeDays.options.first;
  String _category = '';
  String _q = '';

  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];
  List<String> _categories = [];
  List<QbizoRow> _view = [];

  static const _periods = ['All stock', 'This month', 'Last 30 days', 'Last 3 months', 'This year', 'Custom'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  AgeingQuery get _query {
    final t = DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    switch (_period) {
      case 'This month':
        return AgeingQuery(from: DateTime(t.year, t.month, 1), to: today, age: _age);
      case 'Last 30 days':
        return AgeingQuery(from: today.subtract(const Duration(days: 29)), to: today, age: _age);
      case 'Last 3 months':
        return AgeingQuery(from: DateTime(t.year, t.month - 2, 1), to: today, age: _age);
      case 'This year':
        return AgeingQuery(from: DateTime(t.year, 1, 1), to: today, age: _age);
      case 'Custom':
        if (_custom != null) return AgeingQuery(from: _custom!.start, to: _custom!.end, age: _age);
    }
    return AgeingQuery(age: _age);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _rows = await QbizoApi.rows('ageing', _query.params);
      _categories = _rows.map(AgeingQuery.catOf).toSet().toList()..sort();
      if (_category.isNotEmpty && !_categories.contains(_category)) _category = '';
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs an Offline ERP menu).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    _refilter();
    if (mounted) setState(() => _loading = false);
  }

  void _refilter() => _view = AgeingQuery.filter(_rows, _category, _q);

  Future<void> _pickPeriod(String p) async {
    if (p == 'Custom') {
      final now = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2015),
        lastDate: now,
        initialDateRange: _custom ?? DateTimeRange(start: DateTime(now.year, now.month, 1), end: now),
        helpText: 'Stock that came in between',
      );
      if (r == null) return;
      _custom = r;
    }
    setState(() => _period = p);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final header = _header();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Stock Ageing'),
        actions: [
          PopupMenuButton<Widget>(
            tooltip: 'Stock reports',
            icon: const Icon(Icons.assessment_outlined),
            onSelected: (screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
            itemBuilder: (_) => const [
              PopupMenuItem(value: SlowMovingScreen(), child: ListTile(leading: Icon(Icons.hourglass_bottom_rounded), title: Text('Slow-moving items'))),
              PopupMenuItem(value: DeadStockScreen(), child: ListTile(leading: Icon(Icons.inventory_2_outlined), title: Text('Dead stock'))),
              PopupMenuItem(value: NegativeStockScreen(), child: ListTile(leading: Icon(Icons.remove_circle_outline), title: Text('Negative stock'))),
            ],
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: 1 + _view.length,
          itemBuilder: (_, i) => i == 0 ? header : _item(_view[i - 1]),
        ),
      ),
    );
  }

  Widget _header() {
    final q = _query;
    final range = q.from == null ? 'all stock in hand' : 'came in ${Fmt.day(q.from)} – ${Fmt.day(q.to)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _chips('Came in', [
          for (final p in _periods)
            ChoiceChip(
              label: Text(
                p == 'Custom' && _custom != null && _period == 'Custom'
                    ? '${Fmt.day(_custom!.start)} – ${Fmt.day(_custom!.end)}'
                    : p,
              ),
              selected: _period == p,
              onSelected: (_) => _pickPeriod(p),
            ),
        ]),
        _chips('Ageing days', [
          for (final a in AgeDays.options)
            ChoiceChip(
              label: Text(a.label),
              selected: _age.label == a.label,
              onSelected: (_) {
                setState(() => _age = a);
                _load();
              },
            ),
        ]),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                decoration: InputDecoration(
                  hintText: 'Search item or code',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onChanged: (v) => setState(() {
                  _q = v;
                  _refilter();
                }),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: DropdownButtonFormField<String>(
                key: ValueKey('$_category|${_categories.length}'),
                initialValue: _category,
                isExpanded: true,
                isDense: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All categories', overflow: TextOverflow.ellipsis),
                  ),
                  for (final c in _categories)
                    DropdownMenuItem(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _category = v ?? '';
                  _refilter();
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${_age.label == 'Any age' ? 'Any age' : _age.label} · $range · ages up to today (FIFO)',
          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
        ),
        const SizedBox(height: 10),
        if (_loading && _rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.danger),
            ),
          )
        else if (_view.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'No stock matches these filters.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          )
        else ...[
          _summary(),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _chips(String title, List<Widget> chips) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: c)],
          ),
        ),
      ],
    ),
  );

  static const _bands = [
    ('0–30', 'v30', Color(0xFF07533D)),
    ('31–60', 'v60', Color(0xFF669999)),
    ('61–90', 'v90', Color(0xFFCFA86E)),
    ('91–180', 'v180', Color(0xFFE0A458)),
    ('180+', 'v181', Color(0xFFD9534F)),
  ];

  Widget _summary() {
    double sum(String f) => _view.fold(0.0, (s, r) => s + Fmt.toDouble(r[f]));
    final cost = sum('stock_cost');
    final avg = cost > 0
        ? _view.fold(0.0, (s, r) => s + Fmt.toDouble(r['avg_age']) * Fmt.toDouble(r['stock_cost'])) / cost
        : 0.0;
    final noSale = _view.where((r) => Fmt.toInt(r['days_no_sale']) >= 30).toList();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF07533D), Color(0xFF043325)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Stock at cost', style: TextStyle(color: Colors.white70, fontSize: 11)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        Fmt.money(cost, compact: true),
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${_view.length} items',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                  Text('avg age ${avg.round()} days', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (cost > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Row(
                children: [
                  for (final b in _bands)
                    if (sum(b.$2) > 0)
                      Expanded(
                        flex: (sum(b.$2) * 1000 / cost).round().clamp(1, 1000),
                        child: Container(height: 8, color: b.$3),
                      ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final b in _bands)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: b.$3, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${b.$1} d ${Fmt.money(sum(b.$2), compact: true)}',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ],
                ),
            ],
          ),
          if (noSale.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${noSale.length} items not sold for 30+ days · '
              '${Fmt.money(noSale.fold(0.0, (s, r) => s + Fmt.toDouble(r['stock_cost'])), compact: true)}',
              style: const TextStyle(color: Color(0xFFFFC9C7), fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  static Color _ageColor(int d) => d > 90
      ? AppTheme.danger
      : d > 60
      ? const Color(0xFFC27C0E)
      : d > 30
      ? AppTheme.warning
      : AppTheme.success;

  Widget _item(QbizoRow r) {
    final age = Fmt.toInt(r['max_age']);
    final color = _ageColor(age);
    final lastSale = Fmt.str(r['last_sale']);
    final all = Fmt.toDouble(r['stock_all']), stock = Fmt.toDouble(r['stock']);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppTheme.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(r['item_id']), title: Fmt.str(r['item'])),
          ),
        ),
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
                        Text(
                          Fmt.str(r['item']).trim(),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          '${Fmt.str(r['code'])} · ${AgeingQuery.catOf(r)}',
                          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$age days',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _fact(
                    'Stock',
                    all > stock + 0.0001 ? '${Fmt.qty(stock)} of ${Fmt.qty(all)}' : Fmt.qty(stock),
                    bold: true,
                  ),
                  _fact('At cost', Fmt.money(r['stock_cost'], compact: true)),
                  _fact('Avg age', '${Fmt.toInt(r['avg_age'])} d'),
                  _fact('Since', Fmt.day(r['oldest'])),
                  _fact('Last sale', lastSale.isEmpty ? 'never' : Fmt.day(lastSale)),
                ],
              ),
            ],
          ),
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
            fontSize: 12,
            color: AppTheme.textPrimary,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
