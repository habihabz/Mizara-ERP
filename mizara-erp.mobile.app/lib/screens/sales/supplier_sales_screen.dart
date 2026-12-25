import 'package:flutter/material.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../items/item_detail_screen.dart';

/// One supplier's totals in the period (from the item rows of Qbizo "supplierSales").
class SupplierSalesRow {
  final int id;
  final String supplier;
  final String phone;
  final List<QbizoRow> items = [];
  double qty = 0, sales = 0, profit = 0, prevSales = 0, prevProfit = 0;
  int? bills;
  double share = 0, profitShare = 0;
  SupplierSalesRow(this.id, this.supplier, this.phone);

  static double? gpOf(double profit, double sales) => sales != 0 ? profit * 100 / sales : null;
  double? get gp => gpOf(profit, sales);
  double? get prevGp => gpOf(prevProfit, prevSales);
  double? get growth => prevSales != 0 ? (sales - prevSales) * 100 / prevSales : null;

  /// Item rows → one row per supplier (category filter, search on supplier / item / code), biggest sales first.
  /// Same rules as the web page Offline ERP > Sales by Supplier.
  static List<SupplierSalesRow> build(List<QbizoRow> rows, List<QbizoRow> prev, Map<int, int> bills,
      {String category = '', String search = ''}) {
    bool keep(QbizoRow r) => category.isEmpty || Fmt.str(r['category']) == category;
    final map = <int, SupplierSalesRow>{};
    for (final r in rows) {
      if (!keep(r)) continue;
      final id = Fmt.toInt(r['supplier_id']);
      final g = map.putIfAbsent(id, () => SupplierSalesRow(id, Fmt.str(r['supplier']), Fmt.str(r['phone'])));
      g.items.add(r);
      g.qty += Fmt.toDouble(r['qty']);
      g.sales += Fmt.toDouble(r['sales']);
      g.profit += Fmt.toDouble(r['profit']);
    }
    for (final r in prev) {
      if (!keep(r)) continue;
      final g = map[Fmt.toInt(r['supplier_id'])];
      if (g != null) {
        g.prevSales += Fmt.toDouble(r['sales']);
        g.prevProfit += Fmt.toDouble(r['profit']);
      }
    }
    final q = search.trim().toLowerCase();
    var list = map.values.toList();
    if (q.isNotEmpty) {
      list = list
          .where((g) => '${g.supplier} ${g.items.map((i) => '${i['item']} ${i['code']}').join(' ')}'.toLowerCase().contains(q))
          .toList();
    }
    final total = list.fold(0.0, (s, g) => s + g.sales), totalProfit = list.fold(0.0, (s, g) => s + g.profit);
    for (final g in list) {
      g.share = total != 0 ? g.sales * 100 / total : 0;
      g.profitShare = totalProfit != 0 ? g.profit * 100 / totalProfit : 0;
      g.bills = category.isEmpty ? bills[g.id] : null; // bills are counted per supplier, not per category
    }
    list.sort((a, b) => b.sales.compareTo(a.sales));
    return list;
  }
}

Color gpColor(double? gp) => gp == null
    ? AppTheme.textMuted
    : gp < 10
        ? AppTheme.danger
        : gp < 25
            ? const Color(0xFFC27C0E)
            : AppTheme.success;

String pctText(double? v) => v == null ? '–' : '${v.toStringAsFixed(1)}%';

/// Sales by supplier (Qbizo "supplierSales"): each sale goes to the supplier its batch was bought from; contribution,
/// profit and GP % per supplier against the previous period; tap a supplier for its products.
class SupplierSalesScreen extends StatefulWidget {
  final DateTimeRange range;
  final DateTimeRange previous;
  final String periodLabel;
  const SupplierSalesScreen({super.key, required this.range, required this.previous, required this.periodLabel});

  @override
  State<SupplierSalesScreen> createState() => _SupplierSalesScreenState();
}

class _SupplierSalesScreenState extends State<SupplierSalesScreen> {
  bool _compare = true;
  String _category = '';
  String _q = '';

  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];
  List<QbizoRow> _prev = [];
  Map<int, int> _bills = {};
  List<String> _categories = [];
  List<SupplierSalesRow> _view = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _params(DateTimeRange r) => {'from': Fmt.apiDate(r.start), 'to': Fmt.apiDate(r.end)};

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Future.wait([
        QbizoApi.report('supplierSales', _params(widget.range)),
        if (_compare) QbizoApi.report('supplierSales', _params(widget.previous)),
      ]);
      _rows = res[0].isNotEmpty ? res[0][0] : [];
      _bills = {
        for (final b in (res[0].length > 1 ? res[0][1] : const <QbizoRow>[])) Fmt.toInt(b['supplier_id']): Fmt.toInt(b['bills'])
      };
      _prev = _compare && res.length > 1 && res[1].isNotEmpty ? res[1][0] : [];
      _categories = _rows.map((r) => Fmt.str(r['category'])).toSet().toList()..sort();
      if (!_categories.contains(_category)) _category = '';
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

  void _regroup() => _view = SupplierSalesRow.build(_rows, _prev, _bills, category: _category, search: _q);

  @override
  Widget build(BuildContext context) {
    final header = _header();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Sales by supplier'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load)],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: 1 + _view.length,
          itemBuilder: (_, i) => i == 0 ? header : _card(_view[i - 1]),
        ),
      ),
    );
  }

  Widget _header() {
    final sales = _view.fold(0.0, (s, g) => s + g.sales);
    final profit = _view.fold(0.0, (s, g) => s + g.profit);
    final prevSales = _view.fold(0.0, (s, g) => s + g.prevSales);
    final gp = SupplierSalesRow.gpOf(profit, sales);
    final growth = prevSales != 0 ? (sales - prevSales) * 100 / prevSales : null;
    final top3 = sales != 0 ? _view.take(3).fold(0.0, (s, g) => s + g.sales) * 100 / sales : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.periodLabel, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(
          decoration: InputDecoration(
            hintText: 'Search supplier, item or code',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (v) => setState(() {
            _q = v;
            _regroup();
          }),
        ),
        const SizedBox(height: 8),
        if (_categories.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final c in ['', ..._categories])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(c.isEmpty ? 'All categories' : c),
                    selected: _category == c,
                    onSelected: (_) => setState(() {
                      _category = c;
                      _regroup();
                    }),
                  ),
                ),
            ]),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Compare with previous period', style: TextStyle(fontSize: 13)),
          value: _compare,
          onChanged: (v) {
            setState(() => _compare = v);
            _load();
          },
        ),
        if (_loading && _rows.isEmpty)
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
          )
        else if (_view.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('No sales in this period.', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _kpi('Sales', Fmt.money(sales, compact: true),
                    _compare && growth != null ? '${growth >= 0 ? '▲' : '▼'} ${growth.abs().toStringAsFixed(1)}%' : null),
                _kpi('Profit', Fmt.money(profit, compact: true), 'GP ${pctText(gp)}'),
                _kpi('Suppliers', '${_view.length}', null),
                _kpi('Top 3', pctText(top3), 'of sales'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text('Each sale counts for the supplier its batch was bought from. Tap a supplier for its products.',
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _kpi(String label, String value, String? sub) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
          if (sub != null) Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ],
      );

  Widget _card(SupplierSalesRow g) {
    final growth = g.growth;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppTheme.border)),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => SupplierItemsScreen(row: g, prev: _prev, category: _category, periodLabel: widget.periodLabel)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text(g.supplier,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                ),
                const SizedBox(width: 8),
                Text(Fmt.money(g.sales), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (g.share / 100).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: AppTheme.border,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 12, runSpacing: 4, children: [
                _fact('Share', pctText(g.share), bold: true),
                _fact('Profit', Fmt.money(g.profit)),
                _fact('GP', pctText(g.gp), color: gpColor(g.gp)),
                _fact('Items', '${g.items.length}'),
                if (g.bills != null) _fact('Bills', '${g.bills}'),
                if (_compare && growth != null)
                  _fact('vs before', '${growth >= 0 ? '+' : ''}${growth.toStringAsFixed(1)}%',
                      color: growth < 0 ? AppTheme.danger : AppTheme.success),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _fact(String label, String value, {bool bold = false, Color? color}) => RichText(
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

/// The products of one supplier in the period: qty, sales, share of the supplier, profit, GP %, average price, stock now.
class SupplierItemsScreen extends StatelessWidget {
  final SupplierSalesRow row;
  final List<QbizoRow> prev;
  final String category;
  final String periodLabel;
  const SupplierItemsScreen({super.key, required this.row, required this.prev, required this.category, required this.periodLabel});

  @override
  Widget build(BuildContext context) {
    final prevByItem = <int, double>{};
    for (final r in prev) {
      if (Fmt.toInt(r['supplier_id']) != row.id) continue;
      final id = Fmt.toInt(r['item_id']);
      prevByItem[id] = (prevByItem[id] ?? 0) + Fmt.toDouble(r['sales']);
    }
    final items = [...row.items]..sort((a, b) => Fmt.toDouble(b['sales']).compareTo(Fmt.toDouble(a['sales'])));
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(row.supplier, overflow: TextOverflow.ellipsis)),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        itemCount: items.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                [
                  periodLabel,
                  if (category.isNotEmpty) category,
                  '${Fmt.money(row.sales)} sales (${pctText(row.share)} of all)',
                  'profit ${Fmt.money(row.profit)} · GP ${pctText(row.gp)}',
                  if (row.phone.isNotEmpty) row.phone,
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            );
          }
          final r = items[i - 1];
          final sales = Fmt.toDouble(r['sales']), profit = Fmt.toDouble(r['profit']), qty = Fmt.toDouble(r['qty']);
          final gp = SupplierSalesRow.gpOf(profit, sales);
          final stock = Fmt.toDouble(r['stock']);
          final ps = prevByItem[Fmt.toInt(r['item_id'])];
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
            elevation: 0,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(r['item_id']), title: Fmt.str(r['item']))),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(Fmt.str(r['item']).trim(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                          Text('${Fmt.str(r['code'])} · ${Fmt.str(r['category'])}',
                              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Text(Fmt.money(sales), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                    ]),
                    const SizedBox(height: 6),
                    Wrap(spacing: 12, runSpacing: 4, children: [
                      _fact('Qty', Fmt.qty(qty)),
                      _fact('Share', pctText(row.sales != 0 ? sales * 100 / row.sales : null)),
                      _fact('Profit', Fmt.money(profit)),
                      _fact('GP', pctText(gp), color: gpColor(gp)),
                      if (qty != 0) _fact('Avg sold at', Fmt.money(sales / qty)),
                      if (r['purchase_price'] != null) _fact('Cost', Fmt.money(r['purchase_price'])),
                      _fact('Stock', Fmt.qty(stock), color: stock <= 0 ? AppTheme.danger : null, bold: true),
                      if (ps != null && ps != 0)
                        _fact('vs before', '${sales >= ps ? '+' : ''}${((sales - ps) * 100 / ps).toStringAsFixed(1)}%',
                            color: sales < ps ? AppTheme.danger : AppTheme.success),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
