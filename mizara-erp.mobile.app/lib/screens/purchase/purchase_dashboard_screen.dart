import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/sales_provider.dart';
import '../items/item_detail_screen.dart';
import '../stock/slow_moving_screen.dart';
import 'over_purchase_screen.dart';

/// Purchase dashboard (Qbizo report "purchaseDash"; same as the web Offline ERP > Purchase Dashboard): purchases and
/// purchase returns for a period vs the period before, per day, weekly comparison, by supplier / group / brand and the
/// purchase bills (tap → lines → item), and SALES VS PURCHASES (Qbizo "daily" + "salesMix": net sales, cost of sales,
/// net purchases, bought − sold, per category / group / brand). Value = quantity × cost per unit on the purchase bill.
class PurchaseDashboardScreen extends StatefulWidget {
  const PurchaseDashboardScreen({super.key});

  @override
  State<PurchaseDashboardScreen> createState() => _PurchaseDashboardScreenState();
}

enum _By { supplier, group, brand }

enum _SvpBy { category, group, brand }

class _SvpRow {
  final String name;
  double sold = 0, sales = 0, cost = 0, bought = 0, purchases = 0;
  _SvpRow(this.name);
  double get diff => purchases - cost;
}

class _Week {
  final String label;
  final int bills;
  final double net;
  final double returns;
  final double? change;
  final bool current;
  _Week(this.label, this.bills, this.net, this.returns, this.change, this.current);
}

class _PurchaseDashboardScreenState extends State<PurchaseDashboardScreen> {
  static final DateFormat _rangeDay = DateFormat('dd MMM yyyy');
  static final DateFormat _wkDay = DateFormat('d MMM');

  SalesPeriod _period = SalesPeriod.thisMonth;
  DateTimeRange? _custom;
  bool _loading = true;
  String? _error;

  QbizoRow? _kpi;
  QbizoRow? _prev;
  List<QbizoRow> _daily = [];
  List<QbizoRow> _suppliers = [];
  List<QbizoRow> _groups = [];
  List<QbizoRow> _brands = [];
  List<QbizoRow> _bills = [];
  _By _by = _By.supplier;
  QbizoRow? _billSupplier;
  bool _showAllBills = false;

  // sales vs purchases (null when the sales reports could not be read)
  double? _netSales;
  double _salesCost = 0, _salesProfit = 0;
  List<QbizoRow> _mix = [];
  _SvpBy _svpBy = _SvpBy.group;

  List<_Week> _weeks = [];
  List<double?> _weekNow = List.filled(7, null);
  List<double> _weekBefore = List.filled(7, 0);
  double _weekBeforeSoFar = 0;

  DateTimeRange get _range => SalesProvider.rangeFor(_period, DateTime.now(), _custom);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, String> _params(DateTimeRange r) => {'from': Fmt.apiDate(r.start), 'to': Fmt.apiDate(r.end)};

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = _range;
      final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
      final mon = today.subtract(Duration(days: today.weekday - 1));
      final res = await Future.wait([
        QbizoApi.report('purchaseDash', _params(r)),
        QbizoApi.report('purchaseDash', _params(SalesProvider.previousFor(_period, r))),
        QbizoApi.report('purchaseDash', _params(DateTimeRange(start: mon.subtract(const Duration(days: 35)), end: today))),
      ]);
      final s = res[0];
      QbizoRow? first(List<List<QbizoRow>> sets, int i) => sets.length > i && sets[i].isNotEmpty ? sets[i].first : null;
      List<QbizoRow> set(List<List<QbizoRow>> sets, int i) => sets.length > i ? sets[i] : [];
      _kpi = first(s, 0);
      _prev = first(res[1], 0);
      _daily = set(s, 1);
      _suppliers = set(s, 2);
      _groups = set(s, 3);
      _brands = set(s, 4);
      _bills = set(s, 5);
      if (_billSupplier != null && !_suppliers.any((x) => Fmt.toInt(x['supplier_id']) == Fmt.toInt(_billSupplier!['supplier_id']))) {
        _billSupplier = null;
      }
      _buildWeeks(set(res[2], 1), today, mon);
      // sales for the same period; the purchase figures still show when these cannot be read
      try {
        final sales = await Future.wait([
          QbizoApi.report('daily', _params(r)),
          QbizoApi.report('salesMix', {..._params(r), 'split': 'total'}),
        ]);
        final days = set(sales[0], 0);
        _mix = set(sales[1], 0);
        _netSales = days.fold<double>(0, (t, d) => t + Fmt.toDouble(d['net_sales']));
        final lineSales = _mix.fold<double>(0, (t, m) => t + Fmt.toDouble(m['sales']));
        _salesProfit = _mix.fold<double>(0, (t, m) => t + Fmt.toDouble(m['profit']));
        _salesCost = lineSales - _salesProfit;
      } catch (_) {
        _netSales = null;
        _mix = [];
      }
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

  /// This week so far vs the same days last week (Mon..Sun) and the last 5 weeks, each vs the week before.
  void _buildWeeks(List<QbizoRow> days, DateTime today, DateTime mon) {
    final byDay = {for (final d in days) Fmt.str(d['day']).substring(0, math.min(10, Fmt.str(d['day']).length)): d};
    double net(DateTime d) => Fmt.toDouble(byDay[Fmt.apiDate(d)]?['net']);
    ({int bills, double net, double returns}) sum(DateTime from, DateTime to) {
      var b = 0, n = 0.0, r = 0.0;
      for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) {
        final x = byDay[Fmt.apiDate(d)];
        if (x == null) continue;
        b += Fmt.toInt(x['bills']);
        n += Fmt.toDouble(x['net']);
        r += Fmt.toDouble(x['returns']);
      }
      return (bills: b, net: n, returns: r);
    }

    double? chg(double a, double b) => b == 0 ? null : (a - b) * 100 / b;
    final soFar = today.difference(mon).inDays;
    final weeks = <_Week>[];
    for (var w = 0; w < 5; w++) {
      final from = mon.subtract(Duration(days: 7 * w));
      final to = w == 0 ? today : from.add(const Duration(days: 6));
      final t = sum(from, to);
      final p = sum(from.subtract(const Duration(days: 7)), to.subtract(const Duration(days: 7)));
      final name = w == 0 ? 'This week' : w == 1 ? 'Last week' : '$w weeks ago';
      weeks.add(_Week('$name · ${_wkDay.format(from)} – ${_wkDay.format(to)}', t.bills, t.net, t.returns, chg(t.net, p.net), w == 0));
    }
    _weeks = weeks;
    _weekNow = [for (var i = 0; i < 7; i++) i <= soFar ? net(mon.add(Duration(days: i))) : null];
    _weekBefore = [for (var i = 0; i < 7; i++) net(mon.add(Duration(days: i - 7)))];
    _weekBeforeSoFar = sum(mon.subtract(const Duration(days: 7)), today.subtract(const Duration(days: 7))).net;
  }

  Future<void> _pick(SalesPeriod p) async {
    if (p != SalesPeriod.custom) {
      _period = p;
      await _load();
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2, now.month, now.day),
      lastDate: now,
      initialDateRange: _custom ?? _range,
      helpText: 'Purchases between',
    );
    if (picked == null || !mounted) return;
    _custom = picked;
    _period = SalesPeriod.custom;
    await _load();
  }

  String _rangeText(DateTimeRange r) => r.start == r.end
      ? DateFormat('EEEE, dd MMM yyyy').format(r.start)
      : '${_rangeDay.format(r.start)} – ${_rangeDay.format(r.end)}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Purchase Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Over-purchased items',
            icon: const Icon(Icons.inventory_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OverPurchaseScreen())),
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
        bottom: PreferredSize(preferredSize: const Size.fromHeight(52), child: _periodChips()),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _rangeText(_range),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                  ),
                ),
                if (_loading && _kpi != null)
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading && _kpi == null)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
              )
            else if (_kpi != null) ...[
              _hero(_kpi!),
              const SizedBox(height: 12),
              _kpis(_kpi!),
              const SizedBox(height: 16),
              _section('DAILY PURCHASES', _daily.isEmpty ? const _Empty('No purchases in this period.') : _DayBars(days: _daily)),
              const SizedBox(height: 16),
              if (_weeks.isNotEmpty) ...[_section('WEEKLY COMPARISON', _weekly()), const SizedBox(height: 16)],
              if (_netSales != null) ...[_section('SALES VS PURCHASES', _svp()), const SizedBox(height: 16)],
              _overLink(),
              const SizedBox(height: 8),
              _slowLink(),
              const SizedBox(height: 16),
              _section('PURCHASES BY', _byList()),
              const SizedBox(height: 16),
              _section('PURCHASE BILLS', _billList()),
              const SizedBox(height: 10),
              const Text(
                'Value = quantity × cost per unit on the purchase bill (before bill-level discounts / charges). '
                'Returns are purchase returns to suppliers. Brand = the brand on the purchase batch ("GENERAL" = none).',
                style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _periodChips() => SizedBox(
    height: 52,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        for (final p in SalesPeriod.values)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(p.label),
              avatar: p == SalesPeriod.custom ? const Icon(Icons.date_range_rounded, size: 16) : null,
              selected: _period == p,
              showCheckmark: false,
              selectedColor: AppTheme.primary.withValues(alpha: 0.14),
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _period == p ? AppTheme.primary : AppTheme.textSecondary,
              ),
              side: BorderSide(color: _period == p ? AppTheme.primary : AppTheme.border),
              onSelected: (_) => _pick(p),
            ),
          ),
      ],
    ),
  );

  // ─── headline + cards ───
  Widget _hero(QbizoRow d) {
    final net = Fmt.toDouble(d['net']);
    final prevNet = _prev == null ? null : Fmt.toDouble(_prev!['net']);
    final change = prevNet != null && prevNet > 0 ? (net - prevNet) * 100 / prevNet : null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F766E), Color(0xFF115E59)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Net purchases', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Fmt.money(net, compact: true),
              style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (change != null)
                _pill(
                  '${change >= 0 ? '▲' : '▼'} ${change.abs().toStringAsFixed(change.abs() < 10 ? 1 : 0)}%',
                  change >= 0 ? const Color(0xFF34D399) : const Color(0xFFFCA5A5),
                ),
              Text(
                prevNet == null ? '${Fmt.toInt(d['bills'])} bills' : '${_period.compareLabel} (${Fmt.money(prevNet, compact: true)})',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
    child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800)),
  );

  Widget _kpis(QbizoRow d) {
    final bills = Fmt.toInt(d['bills']);
    final purchases = Fmt.toDouble(d['purchases']);
    final days = Fmt.toInt(d['days_with_purchases']);
    final returns = Fmt.toDouble(d['returns']);
    final top = _suppliers.isNotEmpty ? Fmt.str(_suppliers.first['supplier']) : '';
    return _grid([
      _card('Purchase bills', '$bills', '$days buying day${days == 1 ? '' : 's'}', Icons.receipt_long_rounded, AppTheme.info),
      _card('Average bill', Fmt.money(bills > 0 ? purchases / bills : 0, compact: true), 'per bill', Icons.shopping_basket_rounded, AppTheme.primary),
      _card('Suppliers', '${Fmt.toInt(d['suppliers'])}', top.isEmpty ? 'bought from' : 'top: $top', Icons.local_shipping_rounded, AppTheme.accent),
      _card('Items bought', '${Fmt.toInt(d['items'])}', '${Fmt.qty(d['qty'])} pieces', Icons.inventory_2_rounded, AppTheme.primaryDark),
      _card('Per buying day', Fmt.money(days > 0 ? Fmt.toDouble(d['net']) / days : 0, compact: true), 'average net', Icons.calendar_today_rounded, AppTheme.warning),
      _card(
        'Returns',
        Fmt.money(returns, compact: true),
        '${Fmt.toInt(d['return_bills'])} return bills',
        Icons.assignment_return_rounded,
        returns > 0 ? AppTheme.danger : AppTheme.textSecondary,
      ),
    ]);
  }

  Widget _grid(List<Widget> cards) => LayoutBuilder(
    builder: (ctx, c) {
      final perRow = c.maxWidth >= 720 ? 3 : 2;
      final w = (c.maxWidth - 12 * (perRow - 1)) / perRow;
      return Wrap(spacing: 12, runSpacing: 12, children: cards.map((k) => SizedBox(width: w, child: k)).toList());
    },
  );

  Widget _card(String title, String value, String sub, IconData icon, Color color) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppTheme.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: color, size: 16),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
        ),
        const SizedBox(height: 2),
        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
      ],
    ),
  );

  Widget _section(String title, Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1, color: AppTheme.textSecondary),
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );

  // ─── weekly comparison ───
  Widget _weekly() {
    final now = _weeks.first.net;
    final before = _weekBeforeSoFar;
    final change = before == 0 ? null : (now - before) * 100 / before;
    final top = [..._weekBefore, ..._weekNow.whereType<double>()].fold<double>(0, math.max);
    const names = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    Widget chg(double? c, {double size = 12}) => Text(
      c == null ? '–' : '${c >= 0 ? '▲' : '▼'} ${c.abs().toStringAsFixed(1)}%',
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: c == null ? AppTheme.textMuted : (c >= 0 ? AppTheme.success : AppTheme.danger),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              'This week ${Fmt.money(now, compact: true)}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
            ),
            chg(change, size: 13),
          ],
        ),
        Text('Same days last week ${Fmt.money(before, compact: true)}', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
        const SizedBox(height: 12),
        SizedBox(
          height: 96,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _wkBar(top == 0 ? 0 : math.max(0, _weekBefore[i]) / top, const Color(0xFFD9C9A3)),
                          const SizedBox(width: 2),
                          _wkBar(top == 0 || _weekNow[i] == null ? 0 : math.max(0, _weekNow[i]!) / top, AppTheme.primary),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(names[i], style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _legend(const Color(0xFFD9C9A3), 'Last week'),
            const SizedBox(width: 14),
            _legend(AppTheme.primary, 'This week'),
          ],
        ),
        const Divider(height: 22, color: AppTheme.border),
        for (final w in _weeks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        w.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: w.current ? FontWeight.w800 : FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      Text(
                        '${w.bills} bills${w.returns > 0 ? ' · returns ${Fmt.money(w.returns, compact: true)}' : ''}',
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
                      Fmt.money(w.net, compact: true),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                    ),
                    chg(w.change, size: 11),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _wkBar(double f, Color c) => Container(
    width: 9,
    height: 4 + 70 * f.clamp(0, 1),
    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
  );

  Widget _legend(Color c, String t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 5),
      Text(t, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
    ],
  );

  Widget _slowLink() => Material(
    color: AppTheme.danger.withValues(alpha: 0.08),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SlowMovingScreen())),
      child: const Padding(
        padding: EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.hourglass_bottom_rounded, color: AppTheme.danger),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Slow-moving items', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                  Text('Stock that sells slowly or not at all, and its value',
                      style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
          ],
        ),
      ),
    ),
  );

  Widget _overLink() => Material(
    color: AppTheme.warning.withValues(alpha: 0.10),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OverPurchaseScreen())),
      child: const Padding(
        padding: EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.inventory_rounded, color: AppTheme.warning),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Over-purchased items', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                  Text('Bought more than they sell: excess pieces and their value',
                      style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
          ],
        ),
      ),
    ),
  );

  // ─── sales vs purchases ───
  String _svpName(QbizoRow r) {
    final v = Fmt.str(_svpBy == _SvpBy.category ? r['category'] : _svpBy == _SvpBy.brand ? r['brand'] : r['item_group']).trim();
    if (v.isEmpty || v == 'Other' || v == 'No group') {
      return _svpBy == _SvpBy.brand ? 'GENERAL' : _svpBy == _SvpBy.group ? 'No group' : 'Other';
    }
    return v;
  }

  List<_SvpRow> _svpRows() {
    final map = <String, _SvpRow>{};
    _SvpRow row(String n) => map.putIfAbsent(n.toUpperCase(), () => _SvpRow(n));
    for (final m in _mix) {
      final x = row(_svpName(m));
      x.sold += Fmt.toDouble(m['qty']);
      x.sales += Fmt.toDouble(m['sales']);
      x.cost += Fmt.toDouble(m['sales']) - Fmt.toDouble(m['profit']);
    }
    for (final p in _svpBy == _SvpBy.brand ? _brands : _groups) {
      final x = row(_svpName(p));
      x.bought += Fmt.toDouble(p['qty']);
      x.purchases += Fmt.toDouble(p['net']);
    }
    return map.values.toList()..sort((a, b) => (b.sales + b.purchases).compareTo(a.sales + a.purchases));
  }

  Widget _svp() {
    final purchases = Fmt.toDouble(_kpi?['net']);
    final diff = purchases - _salesCost;
    final ratio = _salesCost > 0 ? purchases * 100 / _salesCost : null;
    final rows = _svpRows();
    final top = rows.take(12).fold<double>(0, (t, r) => math.max(t, math.max(r.cost, r.purchases)));
    Widget fig(String label, String value, String sub, {Color color = AppTheme.textPrimary}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color)),
        ),
        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
      ],
    );
    Widget tab(String label, _SvpBy b) => ChoiceChip(
      label: Text(label),
      selected: _svpBy == b,
      showCheckmark: false,
      selectedColor: AppTheme.primary,
      labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _svpBy == b ? Colors.white : AppTheme.textPrimary),
      onSelected: (_) => setState(() => _svpBy = b),
    );
    Widget bar(double v, Color c) => ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: LinearProgressIndicator(
        value: top <= 0 ? 0 : (v / top).clamp(0.0, 1.0),
        minHeight: 6,
        backgroundColor: AppTheme.surfaceMuted,
        valueColor: AlwaysStoppedAnimation(c),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(builder: (ctx, c) {
          final w = (c.maxWidth - 12) / 2;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            SizedBox(width: w, child: fig('Net sales', Fmt.money(_netSales, compact: true), 'profit ${Fmt.money(_salesProfit, compact: true)}')),
            SizedBox(width: w, child: fig('Cost of sales', Fmt.money(_salesCost, compact: true), 'what the sold items cost')),
            SizedBox(width: w, child: fig('Net purchases', Fmt.money(purchases, compact: true), 'less returns', color: AppTheme.accent)),
            SizedBox(
              width: w,
              child: fig(
                'Bought − sold',
                Fmt.money(diff, compact: true),
                '${diff > 0 ? 'stock grew' : diff < 0 ? 'stock ran down' : 'even'}${ratio == null ? '' : ' · ${ratio.toStringAsFixed(0)}%'}',
                color: diff > 0 ? AppTheme.warning : AppTheme.success,
              ),
            ),
          ]);
        }),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          tab('Category', _SvpBy.category),
          tab('Group', _SvpBy.group),
          tab('Brand', _SvpBy.brand),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _legend(AppTheme.primary, 'Cost of sales'),
          const SizedBox(width: 14),
          _legend(AppTheme.accent, 'Purchases'),
        ]),
        const SizedBox(height: 10),
        if (rows.isEmpty) const _Empty('No sales or purchases in this period.'),
        for (final r in rows.take(12))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                    ),
                    Text(
                      '${r.diff >= 0 ? '+' : '−'}${Fmt.money(r.diff.abs(), compact: true)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: r.diff > 0 ? AppTheme.warning : AppTheme.success),
                    ),
                  ],
                ),
                Text(
                  'Sold ${Fmt.qty(r.sold)} · ${Fmt.money(r.sales, compact: true)} (cost ${Fmt.money(r.cost, compact: true)}) · '
                  'bought ${Fmt.qty(r.bought)} · ${Fmt.money(r.purchases, compact: true)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 5),
                bar(r.cost, AppTheme.primary),
                const SizedBox(height: 3),
                bar(r.purchases, AppTheme.accent),
              ],
            ),
          ),
        if (rows.length > 12) Text('and ${rows.length - 12} more', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
        const SizedBox(height: 4),
        const Text(
          'Cost of sales = sales − profit on the bill lines. + = bought more than sold (stock grew), − = stock ran down.',
          style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
        ),
      ],
    );
  }

  // ─── by supplier / group / brand ───
  Widget _byList() {
    final rows = _by == _By.group ? _groups : _by == _By.brand ? _brands : _suppliers;
    final total = Fmt.toDouble(_kpi?['net']);
    final colors = [AppTheme.primary, AppTheme.accent, AppTheme.info, AppTheme.warning, AppTheme.primaryDark];
    Widget tab(String label, IconData icon, _By b) => ChoiceChip(
      avatar: Icon(icon, size: 16, color: _by == b ? Colors.white : AppTheme.textSecondary),
      label: Text(label),
      selected: _by == b,
      showCheckmark: false,
      selectedColor: AppTheme.primary,
      labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _by == b ? Colors.white : AppTheme.textPrimary),
      onSelected: (_) => setState(() => _by = b),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          tab('Supplier', Icons.local_shipping_outlined, _By.supplier),
          tab('Group', Icons.account_tree_outlined, _By.group),
          tab('Brand', Icons.sell_outlined, _By.brand),
        ]),
        const SizedBox(height: 14),
        if (rows.isEmpty) const _Empty('No purchases in this period.'),
        for (var i = 0; i < rows.length && i < 15; i++) _shareRow(rows[i], total, colors[i % colors.length]),
        if (rows.length > 15)
          Text('and ${rows.length - 15} more', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
      ],
    );
  }

  Widget _shareRow(QbizoRow r, double total, Color color) {
    final name = _by == _By.group ? Fmt.str(r['item_group']) : _by == _By.brand ? Fmt.str(r['brand']) : Fmt.str(r['supplier']);
    final value = Fmt.toDouble(r['net']);
    final returns = Fmt.toDouble(r['returns']);
    final sub = [
      if (_by == _By.supplier) '${Fmt.toInt(r['bills'])} bills',
      if (_by == _By.group && Fmt.str(r['category']).isNotEmpty) Fmt.str(r['category']),
      '${Fmt.toInt(r['items'])} items · ${Fmt.qty(r['qty'])} pcs',
      if (_by != _By.supplier) '${Fmt.toInt(r['suppliers'])} suppliers',
      if (returns > 0) 'returns ${Fmt.money(returns, compact: true)}',
    ].join(' · ');
    final share = total > 0 ? value / total : 0.0;
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 12),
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
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                    Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Fmt.money(value, compact: true),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                  Text('${(share * 100).toStringAsFixed(share * 100 < 10 ? 1 : 0)}%', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                ],
              ),
              if (_by == _By.supplier) const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: share.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppTheme.surfaceMuted,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ],
      ),
    );
    if (_by != _By.supplier) return row;
    return InkWell(
      onTap: () => setState(() {
        _billSupplier = r;
        _showAllBills = false;
      }),
      child: row,
    );
  }

  // ─── bills ───
  Widget _billList() {
    final sup = _billSupplier;
    final rows = _bills.where((b) => sup == null || Fmt.toInt(b['supplier_id']) == Fmt.toInt(sup['supplier_id'])).toList();
    final shown = _showAllBills ? rows : rows.take(15).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sup != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InputChip(
              label: Text(Fmt.str(sup['supplier']), overflow: TextOverflow.ellipsis),
              onDeleted: () => setState(() => _billSupplier = null),
              deleteIcon: const Icon(Icons.close_rounded, size: 16),
            ),
          ),
        if (rows.isEmpty) const _Empty('No bills.'),
        for (final b in shown) _bill(b),
        if (!_showAllBills && rows.length > 15)
          TextButton(onPressed: () => setState(() => _showAllBills = true), child: Text('Show all ${rows.length} bills')),
      ],
    );
  }

  Widget _bill(QbizoRow b) {
    final ret = Fmt.str(b['type']) == 'Return';
    return InkWell(
      onTap: () => _openBill(b),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(Fmt.str(b['supplier']), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                  Text(
                    '${Fmt.day(b['date'])} ${Fmt.str(b['time'])} · No ${Fmt.str(b['bill_no'])} · ${Fmt.toInt(b['lines'])} lines · ${Fmt.qty(b['qty'])} pcs',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                  '${ret ? '−' : ''}${Fmt.money(b['amount'], compact: true)}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: ret ? AppTheme.danger : AppTheme.textPrimary),
                ),
                if (ret) const Text('Return', style: TextStyle(fontSize: 10, color: AppTheme.danger, fontWeight: FontWeight.w700)),
              ],
            ),
            const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  Future<void> _openBill(QbizoRow b) async {
    final canItems = context.read<AuthProvider>().can('items');
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => FutureBuilder<List<List<QbizoRow>>>(
          future: QbizoApi.report('purchaseBill', {'id': Fmt.toInt(b['id']), 'type': Fmt.toInt(b['vtype'])}),
          builder: (ctx, snap) {
            final lines = snap.data != null && snap.data!.length > 1 ? snap.data![1] : <QbizoRow>[];
            final ret = Fmt.str(b['type']) == 'Return';
            return ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                Text('${ret ? 'Purchase return' : 'Purchase'} ${Fmt.str(b['bill_no'])}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                Text('${Fmt.day(b['date'])} ${Fmt.str(b['time'])} · ${Fmt.str(b['supplier'])}',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                const SizedBox(height: 4),
                Text('${Fmt.toInt(b['lines'])} lines · ${Fmt.qty(b['qty'])} pcs · ${Fmt.money(b['amount'])}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                const SizedBox(height: 10),
                if (snap.connectionState != ConnectionState.done)
                  const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                else if (snap.hasError)
                  const Padding(padding: EdgeInsets.all(24), child: Text('Could not read this bill.', style: TextStyle(color: AppTheme.danger)))
                else
                  for (final l in lines)
                    InkWell(
                      onTap: canItems && Fmt.toInt(l['item_id']) > 0
                          ? () {
                              Navigator.pop(ctx);
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(l['item_id']), title: Fmt.str(l['item']))),
                              );
                            }
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(Fmt.str(l['item']).trim(),
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                                  Text(
                                    [
                                      Fmt.str(l['code']),
                                      if (Fmt.str(l['item_group']).isNotEmpty) Fmt.str(l['item_group']),
                                      if (Fmt.str(l['brand']).isNotEmpty && Fmt.str(l['brand']) != 'GENERAL') Fmt.str(l['brand']),
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(Fmt.money(l['amount']),
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                                Text('${Fmt.qty(l['qty'])} ${Fmt.str(l['unit'])} × ${Fmt.money(l['rate'])}',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                              ],
                            ),
                            if (canItems && Fmt.toInt(l['item_id']) > 0)
                              const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
                          ],
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
  );
}

/// Purchases per day; tap a bar for its value. Scrolls sideways when the bars do not fit.
class _DayBars extends StatefulWidget {
  final List<QbizoRow> days;
  const _DayBars({required this.days});

  @override
  State<_DayBars> createState() => _DayBarsState();
}

class _DayBarsState extends State<_DayBars> {
  static final DateFormat _lbl = DateFormat('d');
  static final DateFormat _full = DateFormat('EEE, dd MMM');
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    double v(int i) => Fmt.toDouble(days[i]['net']);
    final maxV = List.generate(days.length, v).fold<double>(0, math.max);
    final best = List.generate(days.length, v).indexWhere((x) => x == maxV && maxV > 0);
    final sel = _selected ?? best;
    DateTime? dt(int i) => DateTime.tryParse(Fmt.str(days[i]['day']).substring(0, math.min(10, Fmt.str(days[i]['day']).length)));
    const chartH = 150.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 36,
          child: sel < 0
              ? const SizedBox()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${Fmt.money(v(sel), compact: true)}  ·  ${Fmt.toInt(days[sel]['bills'])} bills',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                    ),
                    Text(
                      '${_selected == null ? 'Most: ' : ''}${dt(sel) == null ? '' : _full.format(dt(sel)!)}'
                      '${Fmt.toDouble(days[sel]['returns']) > 0 ? ' · returns ${Fmt.money(days[sel]['returns'], compact: true)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (ctx, c) {
            final slot = math.max(26.0, c.maxWidth / days.length);
            final width = slot * days.length;
            final chart = SizedBox(
              width: width,
              height: chartH + 20,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < days.length; i++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _selected = _selected == i ? null : i),
                      child: SizedBox(
                        width: slot,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: maxV <= 0 ? 2 : math.max(2, chartH * math.max(0, v(i)) / maxV),
                              margin: EdgeInsets.symmetric(horizontal: math.min(6, slot * 0.18)),
                              decoration: BoxDecoration(
                                color: i == sel ? AppTheme.primary : AppTheme.primaryLight.withValues(alpha: 0.45),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              height: 16,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  dt(i) == null ? '' : _lbl.format(dt(i)!),
                                  style: TextStyle(fontSize: 10, color: i == sel ? AppTheme.primary : AppTheme.textMuted),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
            return width > c.maxWidth + 0.5
                ? SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: chart)
                : chart;
          },
        ),
      ],
    );
  }
}
