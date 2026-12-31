import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'recent_bills.dart';
import 'sales_invoices_screen.dart';
import 'sales_mix_screen.dart';
import 'supplier_sales_screen.dart';
import '../items/item_detail_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/sales_provider.dart';

/// Sales tab: shop (counter) sales from Qbizo for a period, compared with the period before.
class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> with WidgetsBindingObserver {
  static final DateFormat _rangeDay = DateFormat('dd MMM yyyy');
  Timer? _auto;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = context.read<SalesProvider>();
      if (!s.hasData && !s.isLoading) s.load();
    });
    // Today's sales are read again every minute while the app is open on this screen.
    _auto = Timer.periodic(const Duration(minutes: 1), (_) => _autoTick());
  }

  @override
  void dispose() {
    _auto?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back in the app after a while: read today's figures again at once.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _autoTick();
  }

  bool _reachesToday(SalesProvider s) {
    final now = DateTime.now();
    return !s.range.end.isBefore(DateTime(now.year, now.month, now.day));
  }

  void _autoTick() {
    if (!mounted) return;
    final s = context.read<SalesProvider>();
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    if (s.isLoading || s.noAccess || !s.hasData || !_reachesToday(s)) return;
    s.load();
  }

  Future<void> _pick(SalesPeriod p) async {
    final s = context.read<SalesProvider>();
    if (p != SalesPeriod.custom) {
      await s.setPeriod(p);
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2, now.month, now.day),
      lastDate: now,
      initialDateRange: s.customRange ?? s.range,
      helpText: 'Sales between',
    );
    if (picked == null || !mounted) return;
    await s.setPeriod(SalesPeriod.custom, custom: picked);
  }

  String _rangeText(DateTimeRange r) => r.start == r.end
      ? DateFormat('EEEE, dd MMM yyyy').format(r.start)
      : '${_rangeDay.format(r.start)} – ${_rangeDay.format(r.end)}';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SalesProvider>();

    return RefreshIndicator(
      onRefresh: s.load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            elevation: 0,
            backgroundColor: AppTheme.surface,
            title: const Text(
              'Shop Sales',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded, color: AppTheme.textPrimary),
                onPressed: s.isLoading ? null : s.load,
              ),
            ],
            bottom: PreferredSize(preferredSize: const Size.fromHeight(52), child: _periodChips(s)),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _rangeText(s.range),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    if (s.isLoading && s.hasData)
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  ],
                ),
                const SizedBox(height: 12),
                ..._body(s),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodChips(SalesProvider s) => SizedBox(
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
              selected: s.period == p,
              showCheckmark: false,
              selectedColor: AppTheme.primary.withValues(alpha: 0.14),
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: s.period == p ? AppTheme.primary : AppTheme.textSecondary,
              ),
              side: BorderSide(color: s.period == p ? AppTheme.primary : AppTheme.border),
              onSelected: (_) => _pick(p),
            ),
          ),
      ],
    ),
  );

  List<Widget> _body(SalesProvider s) {
    if (s.noAccess) {
      return [
        _message(
          Icons.lock_outline_rounded,
          'Shop sales come from the shop till (Qbizo). Ask an admin to give your role the "Qbizo Reports" menu.',
        ),
      ];
    }
    if (!s.hasData) {
      if (s.isLoading) {
        return [
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ];
      }
      return [_message(Icons.cloud_off_rounded, s.error ?? 'No data yet. Pull down to refresh.')];
    }

    final d = s.summary!;
    return [
      if (s.error != null) ...[_banner(s.error!), const SizedBox(height: 12)],
      _hero(s, d),
      const SizedBox(height: 16),
      _kpis(d),
      const SizedBox(height: 18),
      _section(
        s.trendIsHourly ? 'SALES BY HOUR' : 'DAILY NET SALES',
        s.trend.isEmpty
            ? const _Empty('No sales in this period.')
            : _BarChart(bars: s.trend, key: ValueKey('${s.period}-${s.range.start}-${s.range.end}')),
      ),
      const SizedBox(height: 18),
      _section(
        'RECENT BILLS',
        RecentBills(
          key: ValueKey('${s.loadedAt}-${s.range.start}-${s.range.end}'),
          range: s.range,
          periodLabel: s.period == SalesPeriod.custom
              ? (s.range.start == s.range.end
                    ? Fmt.day(s.range.start)
                    : '${Fmt.day(s.range.start)} – ${Fmt.day(s.range.end)}')
              : s.period.label,
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.tonalIcon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalesInvoicesScreen())),
        icon: const Icon(Icons.receipt_long_rounded, size: 18),
        label: const Text('Sales invoices · deleted bills, discount, GP, customers'),
      ),
      const SizedBox(height: 18),
      if (s.weeks.isNotEmpty) ...[_section('WEEKLY COMPARISON', _weekly(s)), const SizedBox(height: 18)],
      _section('PAYMENTS', _payments(s.payments)),
      const SizedBox(height: 18),
      _section('TOP ITEMS', _topItems(s.topItems)),
      const SizedBox(height: 18),
      _section(
        'CATEGORIES',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _categories(s.categories, s.categoryProfit),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SalesMixScreen(
                    range: s.range,
                    previous: SalesProvider.previousFor(s.period, s.range),
                    periodLabel: s.period == SalesPeriod.custom
                        ? (s.range.start == s.range.end
                              ? Fmt.day(s.range.start)
                              : '${Fmt.day(s.range.start)} – ${Fmt.day(s.range.end)}')
                        : s.period.label,
                  ),
                ),
              ),
              icon: const Icon(Icons.insights_rounded, size: 18),
              label: const Text('By category, group, brand · GP % by period'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SupplierSalesScreen(
                    range: s.range,
                    previous: SalesProvider.previousFor(s.period, s.range),
                    periodLabel: s.period == SalesPeriod.custom
                        ? (s.range.start == s.range.end
                              ? Fmt.day(s.range.start)
                              : '${Fmt.day(s.range.start)} – ${Fmt.day(s.range.end)}')
                        : s.period.label,
                  ),
                ),
              ),
              icon: const Icon(Icons.local_shipping_outlined, size: 18),
              label: const Text('By supplier · share, profit, GP % and products'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text(
        [
          if (Fmt.str(d['last_bill']).isNotEmpty) 'Last bill ${_lastBill(d['last_bill'])}',
          if (s.loadedAt != null) 'updated ${DateFormat('hh:mm:ss a').format(s.loadedAt!)}${_reachesToday(s) ? ' · auto every minute' : ''}',
        ].join(' · '),
        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
      ),
    ];
  }

  String _lastBill(dynamic v) {
    final t = Fmt.date(v);
    return t == null ? Fmt.str(v) : DateFormat('dd MMM, hh:mm a').format(t);
  }

  // ─── headline ───
  Widget _hero(SalesProvider s, Map<String, dynamic> d) {
    final net = Fmt.toDouble(d['sales']) - Fmt.toDouble(d['returns']);
    final bills = Fmt.toInt(d['bills']);
    final prev = s.previous;
    final prevNet = prev == null ? null : Fmt.toDouble(prev['sales']) - Fmt.toDouble(prev['returns']);
    double? change;
    if (prevNet != null && prevNet > 0) change = (net - prevNet) * 100 / prevNet;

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
          const Text(
            'Net sales',
            style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
          ),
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
                )
              else if (prevNet == 0 && net > 0)
                _pill('New', const Color(0xFF34D399)),
              Text(
                prevNet == null ? '$bills bills' : '${s.period.compareLabel} (${Fmt.money(prevNet, compact: true)})',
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
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800),
    ),
  );

  // ─── KPI cards ───
  Widget _kpis(Map<String, dynamic> d) {
    final bills = Fmt.toInt(d['bills']);
    final sales = Fmt.toDouble(d['sales']);
    final profit = Fmt.toDouble(d['profit']);
    final lineSales = Fmt.toDouble(d['line_sales']);
    final margin = lineSales > 0 ? profit * 100 / lineSales : null;
    final returnBills = Fmt.toInt(d['return_bills']);
    // same as the web "Per selling day": net sales / days with at least one bill
    final days = Fmt.toInt(d['days_with_sales']);
    final perDay = days > 0 ? (sales - Fmt.toDouble(d['returns'])) / days : 0.0;

    return _grid([
      _kpi(
        'Bills',
        '$bills',
        '${Fmt.toInt(d['days_with_sales'])} trading days',
        Icons.receipt_long_rounded,
        AppTheme.info,
      ),
      _kpi(
        'Average bill',
        Fmt.money(bills > 0 ? sales / bills : 0, compact: true),
        'per bill',
        Icons.shopping_basket_rounded,
        AppTheme.primary,
      ),
      _kpi(
        'Per selling day',
        Fmt.money(perDay, compact: true),
        'average net sales · $days day${days == 1 ? '' : 's'}',
        Icons.calendar_today_rounded,
        AppTheme.accent,
      ),
      _kpi(
        'Profit',
        Fmt.money(profit, compact: true),
        margin == null ? 'margin –' : 'margin ${margin.toStringAsFixed(1)}%',
        Icons.trending_up_rounded,
        profit >= 0 ? AppTheme.success : AppTheme.danger,
      ),
      _kpi('Items sold', _qty(d['qty']), 'quantity', Icons.inventory_2_rounded, AppTheme.accent),
      _kpi('Cash', Fmt.money(d['cash'], compact: true), 'received', Icons.payments_rounded, AppTheme.primaryDark),
      _kpi(
        'Bank / UPI / Card',
        Fmt.money(d['bank'], compact: true),
        'received',
        Icons.account_balance_rounded,
        AppTheme.info,
      ),
      _kpi('Discount', Fmt.money(d['discount'], compact: true), 'given', Icons.local_offer_rounded, AppTheme.warning),
      _kpi(
        'Returns',
        Fmt.money(d['returns'], compact: true),
        '$returnBills return bills',
        Icons.assignment_return_rounded,
        returnBills > 0 ? AppTheme.danger : AppTheme.textSecondary,
      ),
    ]);
  }

  static String _qty(dynamic v) {
    final q = Fmt.toDouble(v);
    return q == q.roundToDouble() ? NumberFormat.decimalPattern('en_IN').format(q) : q.toStringAsFixed(2);
  }

  Widget _grid(List<Widget> cards) => LayoutBuilder(
    builder: (ctx, c) {
      final perRow = c.maxWidth >= 720 ? 4 : 2;
      final w = (c.maxWidth - 12 * (perRow - 1)) / perRow;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: cards.map((k) => SizedBox(width: w, child: k)).toList(),
      );
    },
  );

  Widget _kpi(String title, String value, String sub, IconData icon, Color color) => Container(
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
          child: Text(
            value,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
        ),
      ],
    ),
  );

  // ─── sections ───
  Widget _section(String title, Widget child) => Container(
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
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );

  Widget _payments(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return const _Empty('No payments in this period.');
    final total = rows.fold<double>(0, (a, r) => a + Fmt.toDouble(r['amount']));
    return Column(
      children: [
        for (final r in rows)
          _shareRow(
            Fmt.str(r['method']),
            '${Fmt.toInt(r['bills'])} bills · ${Fmt.str(r['kind'])}',
            Fmt.toDouble(r['amount']),
            total,
            Fmt.str(r['kind']) == 'Cash' ? AppTheme.primaryDark : AppTheme.info,
          ),
      ],
    );
  }

  /// Sales share per category, with profit and margin % (profit / sales) under each name.
  Widget _categories(List<MapEntry<String, double>> rows, Map<String, double> profit) {
    if (rows.isEmpty) return const _Empty('No sales in this period.');
    final total = rows.fold<double>(0, (a, r) => a + r.value);
    final shown = rows.take(8).toList();
    final rest = rows.skip(8).fold<double>(0, (a, r) => a + r.value);
    final restProfit = rows.skip(8).fold<double>(0, (a, r) => a + (profit[r.key] ?? 0));
    final allProfit = rows.fold<double>(0, (a, r) => a + (profit[r.key] ?? 0));
    String sub(double p, double sales) =>
        'Profit ${Fmt.money(p, compact: true)} · margin ${sales > 0 ? (p * 100 / sales).toStringAsFixed(1) : '0'}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in shown) _shareRow(r.key, sub(profit[r.key] ?? 0, r.value), r.value, total, AppTheme.accent),
        if (rest > 0) _shareRow('Others (${rows.length - 8})', sub(restProfit, rest), rest, total, AppTheme.textMuted),
        Text(
          'All categories: ${sub(allProfit, total)}',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
        ),
      ],
    );
  }

  Widget _shareRow(String name, String? sub, double value, double total, Color color) {
    final share = total > 0 ? value / total : 0.0;
    return Padding(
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
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                    ),
                    if (sub != null)
                      Text(
                        sub,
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
                    Fmt.money(value, compact: true),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                  ),
                  Text(
                    '${(share * 100).toStringAsFixed(share * 100 < 10 ? 1 : 0)}%',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                  ),
                ],
              ),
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
  }

  /// This week vs last week (Mon..Sun bars) and the last 5 weeks with their change vs the week before.
  Widget _weekly(SalesProvider s) {
    final now = s.weeks.first.netSales;
    final before = s.weekBeforeSoFar;
    final change = before == 0 ? null : (now - before) * 100 / before;
    final top = [...s.weekBefore, ...s.weekNow.whereType<double>()].fold<double>(0, math.max);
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
        Text(
          'Same days last week ${Fmt.money(before, compact: true)}',
          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
        ),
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
                          _wkBar(top == 0 ? 0 : s.weekBefore[i] / top, const Color(0xFFD9C9A3)),
                          const SizedBox(width: 2),
                          _wkBar(top == 0 || s.weekNow[i] == null ? 0 : s.weekNow[i]! / top, AppTheme.primary),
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
        for (final w in s.weeks)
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
                        '${w.bills} bills · GP ${w.gpPct == null ? '–' : '${w.gpPct!.toStringAsFixed(1)}%'}',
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
                      Fmt.money(w.netSales, compact: true),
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
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
      ),
      const SizedBox(width: 5),
      Text(t, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
    ],
  );

  Widget _topItems(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return const _Empty('No items sold in this period.');
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 16, color: AppTheme.border),
          // tap an item: its stock, photos, purchases and suppliers
          InkWell(
            onTap: Fmt.toInt(rows[i]['item_id']) > 0 && context.read<AuthProvider>().can('items')
                ? () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          ItemDetailScreen(itemId: Fmt.toInt(rows[i]['item_id']), title: Fmt.str(rows[i]['item'])),
                    ),
                  )
                : null,
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i < 3 ? AppTheme.primary.withValues(alpha: 0.12) : AppTheme.surfaceMuted,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: i < 3 ? AppTheme.primary : AppTheme.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        Fmt.str(rows[i]['item']),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                      ),
                      Text(
                        [
                          'Qty ${_qty(rows[i]['qty'])}',
                          if (Fmt.str(rows[i]['category']).isNotEmpty) Fmt.str(rows[i]['category']),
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
                    Text(
                      Fmt.money(rows[i]['sales'], compact: true),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                    ),
                    Text(
                      'Profit ${Fmt.money(rows[i]['profit'], compact: true)}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.success),
                    ),
                  ],
                ),
                const SizedBox(width: 2),
                if (context.read<AuthProvider>().can('items'))
                  const Icon(Icons.chevron_right, size: 18, color: AppTheme.textMuted),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _message(IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
    child: Column(
      children: [
        Icon(icon, color: AppTheme.textMuted, size: 40),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.4),
        ),
      ],
    ),
  );

  Widget _banner(String text) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: AppTheme.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
    child: Row(
      children: [
        const Icon(Icons.info_outline_rounded, color: AppTheme.warning, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$text Showing the last figures loaded.',
            style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary),
          ),
        ),
      ],
    ),
  );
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

/// Simple bar chart; tap a bar to see its value. Scrolls sideways when the bars do not fit.
class _BarChart extends StatefulWidget {
  final List<SalesBar> bars;
  const _BarChart({required this.bars, super.key});

  @override
  State<_BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<_BarChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final bars = widget.bars;
    final maxV = bars.fold<double>(0, (a, b) => math.max(a, b.value));
    final best = bars.indexWhere((b) => b.value == maxV && maxV > 0);
    final sel = _selected ?? best;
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
                      '${Fmt.money(bars[sel].value, compact: true)}  ·  ${bars[sel].bills} bills',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                    ),
                    Text(
                      _selected == null ? 'Best: ${bars[sel].detail}' : bars[sel].detail,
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
            const minSlot = 26.0;
            final slot = math.max(minSlot, c.maxWidth / bars.length);
            final width = slot * bars.length;
            final chart = SizedBox(
              width: width,
              height: chartH + 20,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < bars.length; i++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _selected = _selected == i ? null : i),
                      child: SizedBox(
                        width: slot,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              height: maxV <= 0 ? 2 : math.max(2, chartH * bars[i].value / maxV),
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
                                  // label every bar when there is room, otherwise every few
                                  (slot >= 30 || i % math.max(1, (30 / slot).ceil()) == 0) ? bars[i].label : '',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: i == sel ? AppTheme.primary : AppTheme.textMuted,
                                    fontWeight: i == sel ? FontWeight.w700 : FontWeight.w500,
                                  ),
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
