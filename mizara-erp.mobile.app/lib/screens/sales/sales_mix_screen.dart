import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

/// One row of the "sales by" list: a category, group or brand with its totals, the previous period and each period.
class MixRow {
  final String name;
  final String category;
  double qty = 0, sales = 0, profit = 0, prevSales = 0, prevProfit = 0;
  final Map<String, double> periodSales = {};
  final Map<String, double> periodProfit = {};
  MixRow(this.name, this.category);

  static double? gpOf(double profit, double sales) => sales != 0 ? profit * 100 / sales : null;
  double? get gp => gpOf(profit, sales);
  double? get prevGp => gpOf(prevProfit, prevSales);
  double? get growth => prevSales != 0 ? (sales - prevSales) * 100 / prevSales : null;
  double? periodGp(String p) => gpOf(periodProfit[p] ?? 0, periodSales[p] ?? 0);
}

/// Qbizo "salesMix" rows (period, category, item_group, brand, qty, sales, profit) grouped by category, group or brand.
/// Same rules as the web page Offline ERP > Sales by Category & Brand.
class SalesMix {
  static const byOptions = {'category': 'Category', 'item_group': 'Group', 'brand': 'Brand'};

  static List<MixRow> build(
    List<QbizoRow> rows,
    List<QbizoRow> prev, {
    String by = 'category',
    String category = '',
    String brand = '',
  }) {
    bool keep(QbizoRow r) =>
        (category.isEmpty || Fmt.str(r['category']) == category) && (brand.isEmpty || Fmt.str(r['brand']) == brand);
    String key(QbizoRow r) =>
        by == 'item_group' ? '${Fmt.str(r['category'])}\u0001${Fmt.str(r['item_group'])}' : Fmt.str(r[by]);
    final map = <String, MixRow>{};
    for (final r in rows.where(keep)) {
      final g = map.putIfAbsent(key(r), () => MixRow(Fmt.str(r[by]), Fmt.str(r['category'])));
      final s = Fmt.toDouble(r['sales']), p = Fmt.toDouble(r['profit']);
      g.qty += Fmt.toDouble(r['qty']);
      g.sales += s;
      g.profit += p;
      final per = Fmt.str(r['period']);
      if (per.isNotEmpty) {
        g.periodSales[per] = (g.periodSales[per] ?? 0) + s;
        g.periodProfit[per] = (g.periodProfit[per] ?? 0) + p;
      }
    }
    for (final r in prev.where(keep)) {
      final g = map[key(r)];
      if (g == null) continue;
      g.prevSales += Fmt.toDouble(r['sales']);
      g.prevProfit += Fmt.toDouble(r['profit']);
    }
    return map.values.toList()..sort((a, b) => b.sales.compareTo(a.sales));
  }

  /// Period keys in order (empty when not split).
  static List<String> periods(List<QbizoRow> rows) =>
      rows.map((r) => Fmt.str(r['period'])).where((p) => p.isNotEmpty).toSet().toList()..sort();

  /// "Dec 2026" for a month, "w/c 30 Nov" for a week, "22 Dec" for a day.
  static String periodLabel(String p, String split) {
    if (split == 'month') {
      final d = DateTime.tryParse('$p-01');
      return d == null ? p : DateFormat('MMM yyyy').format(d);
    }
    final d = DateTime.tryParse(p);
    if (d == null) return p;
    return '${split == 'week' ? 'w/c ' : ''}${DateFormat('dd MMM').format(d)}';
  }
}

/// Sales by category, group or brand (Qbizo "salesMix") for the Sales tab's period: sales, share, profit and GP %,
/// against the period before, and per month / week / day when split.
class SalesMixScreen extends StatefulWidget {
  final DateTimeRange range;
  final DateTimeRange previous;
  final String periodLabel;
  const SalesMixScreen({super.key, required this.range, required this.previous, required this.periodLabel});

  @override
  State<SalesMixScreen> createState() => _SalesMixScreenState();
}

class _SalesMixScreenState extends State<SalesMixScreen> {
  String _by = 'category';
  String _split = 'total';
  bool _compare = true;
  String _category = '';
  String _brand = '';

  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];
  List<QbizoRow> _prev = [];
  List<String> _categories = [];
  List<String> _brands = [];
  List<String> _periods = [];
  List<MixRow> _view = [];

  int get _days => widget.range.end.difference(widget.range.start).inDays + 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _params(DateTimeRange r, String split) => {
    'from': Fmt.apiDate(r.start),
    'to': Fmt.apiDate(r.end),
    'split': split,
  };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Future.wait([
        QbizoApi.rows('salesMix', _params(widget.range, _split)),
        if (_compare) QbizoApi.rows('salesMix', _params(widget.previous, 'total')),
      ]);
      _rows = res[0];
      _prev = _compare ? res[1] : [];
      _categories = _rows.map((r) => Fmt.str(r['category'])).toSet().toList()..sort();
      _brands = _rows.map((r) => Fmt.str(r['brand'])).toSet().toList()..sort();
      _periods = SalesMix.periods(_rows);
      if (!_categories.contains(_category)) _category = '';
      if (!_brands.contains(_brand)) _brand = '';
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs an Offline ERP menu).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    _regroup();
    if (mounted) setState(() => _loading = false);
  }

  void _regroup() => _view = SalesMix.build(_rows, _prev, by: _by, category: _category, brand: _brand);

  static Color _gpColor(double? gp) => gp == null
      ? AppTheme.textMuted
      : gp < 10
      ? AppTheme.danger
      : gp < 25
      ? const Color(0xFFC27C0E)
      : AppTheme.success;

  static String _pct(double? v) => v == null ? '–' : '${v.toStringAsFixed(1)}%';

  @override
  Widget build(BuildContext context) {
    final header = _header();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Sales by category & brand'),
        actions: [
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

  Widget _chips(String title, Map<String, String> options, String value, ValueChanged<String> onPick) => Padding(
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
            children: [
              for (final e in options.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(e.value), selected: value == e.key, onSelected: (_) => onPick(e.key)),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _dropdown(String value, String all, List<String> items, ValueChanged<String> onPick) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$all|$value|${items.length}'),
        initialValue: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(all, overflow: TextOverflow.ellipsis),
          ),
          for (final c in items)
            DropdownMenuItem(
              value: c,
              child: Text(c, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => onPick(v ?? ''),
      );

  Widget _header() {
    final splits = {
      'total': 'Whole period',
      if (_days > 31) 'month': 'By month',
      if (_days > 7) 'week': 'By week',
      if (_days > 1 && _days <= 120) 'day': 'By day',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.periodLabel,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
        ),
        const SizedBox(height: 8),
        _chips(
          'Sales by',
          SalesMix.byOptions,
          _by,
          (v) => setState(() {
            _by = v;
            _regroup();
          }),
        ),
        _chips('Periods', splits, _split, (v) {
          setState(() => _split = v);
          _load();
        }),
        Row(
          children: [
            Expanded(
              child: _dropdown(
                _category,
                'All categories',
                _categories,
                (v) => setState(() {
                  _category = v;
                  _regroup();
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _dropdown(
                _brand,
                'All brands',
                _brands,
                (v) => setState(() {
                  _brand = v;
                  _regroup();
                }),
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _compare,
          title: const Text('Compare with the period before', style: TextStyle(fontSize: 13)),
          onChanged: (v) {
            setState(() => _compare = v);
            _load();
          },
        ),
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
              'No sales in this period.',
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

  Widget _summary() {
    final sales = _view.fold(0.0, (s, g) => s + g.sales);
    final profit = _view.fold(0.0, (s, g) => s + g.profit);
    final prevSales = _view.fold(0.0, (s, g) => s + g.prevSales);
    final prevProfit = _view.fold(0.0, (s, g) => s + g.prevProfit);
    final gp = MixRow.gpOf(profit, sales), prevGp = MixRow.gpOf(prevProfit, prevSales);
    final growth = prevSales != 0 ? (sales - prevSales) * 100 / prevSales : null;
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
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Sales', style: TextStyle(color: Colors.white70, fontSize: 11)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Fmt.money(sales, compact: true),
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                  ),
                ),
                if (_compare && growth != null)
                  Text(
                    '${growth >= 0 ? '▲' : '▼'} ${growth.abs().toStringAsFixed(1)}% vs ${Fmt.money(prevSales, compact: true)}',
                    style: TextStyle(
                      color: growth >= 0 ? const Color(0xFFB7F0D0) : const Color(0xFFFFC9C7),
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text('GP', style: TextStyle(color: Colors.white70, fontSize: 11)),
              Text(
                _pct(gp),
                style: const TextStyle(color: Color(0xFFCFA86E), fontSize: 20, fontWeight: FontWeight.w900),
              ),
              Text(
                'Profit ${Fmt.money(profit, compact: true)}${_compare && prevGp != null ? ' · before ${_pct(prevGp)}' : ''}',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _item(MixRow g) {
    final total = _view.fold(0.0, (s, x) => s + x.sales);
    final share = total != 0 ? g.sales * 100 / total : 0.0;
    final growth = g.growth;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppTheme.border),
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
                        g.name,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                      ),
                      Text(
                        [
                          if (_by == 'item_group') g.category,
                          '${share.toStringAsFixed(share < 10 ? 1 : 0)}% of sales',
                          'qty ${Fmt.qty(g.qty)}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Fmt.money(g.sales, compact: true),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                    ),
                    Text(
                      'GP ${_pct(g.gp)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _gpColor(g.gp)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                'Profit ${Fmt.money(g.profit, compact: true)}',
                if (_compare)
                  g.prevSales == 0
                      ? 'none before'
                      : 'before ${Fmt.money(g.prevSales, compact: true)}'
                            '${growth == null ? '' : ' (${growth >= 0 ? '+' : ''}${growth.toStringAsFixed(1)}%)'}'
                            ' · GP ${_pct(g.prevGp)}',
              ].join(' · '),
              style: TextStyle(
                fontSize: 11,
                color: growth != null && growth < 0 ? AppTheme.danger : AppTheme.textSecondary,
              ),
            ),
            if (_periods.isNotEmpty) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final p in _periods)
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: AppTheme.surfaceMuted, borderRadius: BorderRadius.circular(8)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              SalesMix.periodLabel(p, _split),
                              style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
                            ),
                            Text(
                              Fmt.money(g.periodSales[p] ?? 0, compact: true),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              _pct(g.periodGp(p)),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: _gpColor(g.periodGp(p)),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
