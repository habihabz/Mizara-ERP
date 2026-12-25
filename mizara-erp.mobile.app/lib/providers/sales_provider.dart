import 'package:flutter/material.dart';
import '../core/services/qbizo_api.dart';
import 'package:intl/intl.dart';
import '../core/utils/format.dart';

/// Periods the Sales tab offers. [custom] uses [SalesProvider.customRange].
enum SalesPeriod { today, yesterday, last7, last30, thisMonth, lastMonth, custom }

extension SalesPeriodLabel on SalesPeriod {
  String get label => switch (this) {
    SalesPeriod.today => 'Today',
    SalesPeriod.yesterday => 'Yesterday',
    SalesPeriod.last7 => 'Last 7 days',
    SalesPeriod.last30 => 'Last 30 days',
    SalesPeriod.thisMonth => 'This month',
    SalesPeriod.lastMonth => 'Last month',
    SalesPeriod.custom => 'Custom',
  };

  /// What the comparison is against, e.g. "vs yesterday".
  String get compareLabel => switch (this) {
    SalesPeriod.today => 'vs yesterday',
    SalesPeriod.yesterday => 'vs day before',
    SalesPeriod.last7 => 'vs previous 7 days',
    SalesPeriod.last30 => 'vs previous 30 days',
    SalesPeriod.thisMonth => 'vs same days last month',
    SalesPeriod.lastMonth => 'vs month before',
    SalesPeriod.custom => 'vs previous period',
  };
}

/// One week of the weekly comparison (weeks start Monday; the current week runs up to today).
class SalesWeek {
  final String label;
  final DateTime from;
  final DateTime to;
  final int bills;
  final double netSales;
  final double sales;
  final double profit;

  /// Net sales vs the week before, in % (the current week: vs the same days of last week).
  final double? change;
  final bool current;
  const SalesWeek(
    this.label,
    this.from,
    this.to,
    this.bills,
    this.netSales,
    this.sales,
    this.profit,
    this.change,
    this.current,
  );
  double? get gpPct => sales == 0 ? null : profit * 100 / sales;
}

/// One bar of the trend chart (an hour of one day, or a day of a range).
class SalesBar {
  final String label;
  final String detail;
  final double value;
  final int bills;
  const SalesBar(this.label, this.detail, this.value, this.bills);
}

/// Shop (counter) sales from the offline ERP, Qbizo, through POST /api/Qbizo/getReport:
/// the same named, read-only reports the web "Qbizo Reports" page uses (summary, daily, pattern, payments,
/// topItems, groups). Access = the user's role has the qbizo-reports menu (server returns 403 otherwise).
class SalesProvider extends ChangeNotifier {
  SalesPeriod _period = SalesPeriod.today;
  DateTimeRange? _custom;
  bool _loading = false;
  String? _error;
  bool _noAccess = false;
  DateTime? _loadedAt;
  int _gen = 0;

  Map<String, dynamic>? _summary;
  Map<String, dynamic>? _previous;
  List<SalesBar> _trend = [];
  bool _trendIsHourly = true;
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _topItems = [];
  List<MapEntry<String, double>> _categories = [];
  Map<String, double> _categoryProfit = {};
  List<SalesWeek> _weeks = [];
  List<double?> _weekNow = [];
  List<double> _weekBefore = [];
  double _weekBeforeSoFar = 0;

  SalesPeriod get period => _period;
  DateTimeRange? get customRange => _custom;
  bool get isLoading => _loading;
  String? get error => _error;
  bool get noAccess => _noAccess;
  DateTime? get loadedAt => _loadedAt;
  Map<String, dynamic>? get summary => _summary;
  Map<String, dynamic>? get previous => _previous;
  List<SalesBar> get trend => _trend;
  bool get trendIsHourly => _trendIsHourly;
  List<Map<String, dynamic>> get payments => _payments;
  List<Map<String, dynamic>> get topItems => _topItems;
  List<MapEntry<String, double>> get categories => _categories;

  /// Profit per category (same keys as [categories]); margin % = profit / sales.
  Map<String, double> get categoryProfit => _categoryProfit;

  /// Weekly comparison, always counted back from today (whatever period is picked): newest week first.
  List<SalesWeek> get weeks => _weeks;

  /// Net sales Mon..Sun of this week (null = day still to come) and of last week.
  List<double?> get weekNow => _weekNow;
  List<double> get weekBefore => _weekBefore;

  /// Last week's net sales over the same days this week has had so far.
  double get weekBeforeSoFar => _weekBeforeSoFar;
  bool get hasData => _summary != null;

  DateTimeRange get range => rangeFor(_period, DateTime.now(), _custom);

  Future<void> setPeriod(SalesPeriod p, {DateTimeRange? custom}) async {
    _period = p;
    if (custom != null) _custom = custom;
    await load();
  }

  static DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Dates covered by [p] on [now] (both ends inclusive).
  static DateTimeRange rangeFor(SalesPeriod p, DateTime now, DateTimeRange? custom) {
    final today = _d(now);
    switch (p) {
      case SalesPeriod.today:
        return DateTimeRange(start: today, end: today);
      case SalesPeriod.yesterday:
        final y = today.subtract(const Duration(days: 1));
        return DateTimeRange(start: y, end: y);
      case SalesPeriod.last7:
        return DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today);
      case SalesPeriod.last30:
        return DateTimeRange(start: today.subtract(const Duration(days: 29)), end: today);
      case SalesPeriod.thisMonth:
        return DateTimeRange(start: DateTime(today.year, today.month, 1), end: today);
      case SalesPeriod.lastMonth:
        return DateTimeRange(
          start: DateTime(today.year, today.month - 1, 1),
          end: DateTime(today.year, today.month, 0),
        );
      case SalesPeriod.custom:
        final c = custom ?? DateTimeRange(start: today, end: today);
        return DateTimeRange(start: _d(c.start), end: _d(c.end));
    }
  }

  /// The period to compare with: the same number of days just before, except months, which compare with
  /// the matching days of the month before.
  static DateTimeRange previousFor(SalesPeriod p, DateTimeRange r) {
    if (p == SalesPeriod.thisMonth || p == SalesPeriod.lastMonth) {
      final start = DateTime(r.start.year, r.start.month - 1, 1);
      final lastDay = DateTime(r.start.year, r.start.month, 0).day;
      final endDay = p == SalesPeriod.lastMonth ? lastDay : (r.end.day < lastDay ? r.end.day : lastDay);
      return DateTimeRange(start: start, end: DateTime(start.year, start.month, endDay));
    }
    final days = r.end.difference(r.start).inDays + 1;
    return DateTimeRange(
      start: r.start.subtract(Duration(days: days)),
      end: r.start.subtract(const Duration(days: 1)),
    );
  }

  Map<String, String> _rangeParams(DateTimeRange r) => {'from': Fmt.apiDate(r.start), 'to': Fmt.apiDate(r.end)};

  List<Map<String, dynamic>> _first(List<List<Map<String, dynamic>>> sets) => sets.isEmpty ? const [] : sets.first;

  Future<void> load() async {
    final gen = ++_gen;
    _loading = true;
    _error = null;
    notifyListeners();

    final r = range;
    final prev = previousFor(_period, r);
    final oneDay = r.start == r.end;
    final p = _rangeParams(r);

    try {
      final results = await Future.wait([
        QbizoApi.report('summary', p),
        QbizoApi.report('summary', _rangeParams(prev)),
        QbizoApi.report(oneDay ? 'pattern' : 'daily', p),
        QbizoApi.report('payments', p),
        QbizoApi.report('topItems', {...p, 'limit': 10}),
        QbizoApi.report('groups', p),
        QbizoApi.report('daily', _rangeParams(_weeksRange())),
      ]);
      if (gen != _gen) return; // a newer period was picked meanwhile

      final sum = _first(results[0]);
      final prevSum = _first(results[1]);
      _summary = sum.isNotEmpty ? sum.first : <String, dynamic>{};
      _previous = prevSum.isNotEmpty ? prevSum.first : null;

      _trendIsHourly = oneDay;
      if (oneDay) {
        final byHour = {for (final h in _first(results[2])) Fmt.toInt(h['hour']): h};
        if (byHour.isEmpty) {
          _trend = [];
        } else {
          // from the first to the last busy hour, empty hours included
          final hours = byHour.keys.toList()..sort();
          _trend = [
            for (var h = hours.first; h <= hours.last; h++)
              SalesBar(
                _hourLabel(h),
                '${_hourLabel(h)} – ${_hourLabel(h + 1)}',
                Fmt.toDouble(byHour[h]?['sales']),
                Fmt.toInt(byHour[h]?['bills']),
              ),
          ];
        }
      } else {
        _trend = _first(results[2]).map((d) {
          final day = Fmt.date(d['day']);
          final short = day == null ? Fmt.str(d['day']) : '${day.day}';
          return SalesBar(
            short,
            '${Fmt.day(d['day'])} · ${Fmt.str(d['weekday'])}',
            Fmt.toDouble(d['net_sales']),
            Fmt.toInt(d['bills']),
          );
        }).toList();
      }

      _payments = _first(results[3]);
      _topItems = _first(results[4]);

      final cats = <String, double>{};
      final profit = <String, double>{};
      for (final g in _first(results[5])) {
        final c = Fmt.str(g['category']).trim().isEmpty ? 'Other' : Fmt.str(g['category']).trim();
        cats[c] = (cats[c] ?? 0) + Fmt.toDouble(g['sales']);
        profit[c] = (profit[c] ?? 0) + Fmt.toDouble(g['profit']);
      }
      _categoryProfit = profit;
      _categories = cats.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      _buildWeeks(_first(results[6]));

      _noAccess = false;
      _loadedAt = DateTime.now();
    } on QbizoNoAccess {
      if (gen != _gen) return;
      _noAccess = true;
    } on QbizoSignedOut {
      if (gen != _gen) return; // session ended: ApiService already sends the user to sign in
    } on QbizoFailed catch (e) {
      if (gen != _gen) return;
      _error = e.message;
    } catch (_) {
      if (gen != _gen) return;
      _error = 'Could not reach the server. Pull down to try again.';
    }
    _loading = false;
    notifyListeners();
  }

  /// From the Monday five weeks before this week's Monday to today: 5 weeks shown, each with the week before it.
  static DateTime _monday(DateTime today) => today.subtract(Duration(days: today.weekday - 1));
  DateTimeRange _weeksRange() {
    final today = _d(DateTime.now());
    return DateTimeRange(start: _monday(today).subtract(const Duration(days: 35)), end: today);
  }

  void _buildWeeks(List<Map<String, dynamic>> days) {
    final byDay = <String, Map<String, dynamic>>{for (final d in days) Fmt.str(d['day']).substring(0, 10): d};
    final today = _d(DateTime.now());
    final mon = _monday(today);
    DateTime add(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
    double net(DateTime d) => Fmt.toDouble(byDay[Fmt.apiDate(d)]?['net_sales']);
    ({int bills, double net, double sales, double profit}) sum(DateTime from, DateTime to) {
      var bills = 0;
      double n = 0, s = 0, p = 0;
      for (var d = from; !d.isAfter(to); d = add(d, 1)) {
        final x = byDay[Fmt.apiDate(d)];
        if (x == null) continue;
        bills += Fmt.toInt(x['bills']);
        n += Fmt.toDouble(x['net_sales']);
        s += Fmt.toDouble(x['sales']);
        p += Fmt.toDouble(x['profit']);
      }
      return (bills: bills, net: n, sales: s, profit: p);
    }

    double? chg(double a, double b) => b == 0 ? null : (a - b) * 100 / b;
    final f = DateFormat('d MMM');
    _weeks = [
      for (var w = 0; w < 5; w++)
        () {
          final from = add(mon, -7 * w);
          final to = w == 0 ? today : add(from, 6);
          final t = sum(from, to);
          final prev = sum(add(from, -7), add(to, -7));
          final name = w == 0 ? 'This week' : (w == 1 ? 'Last week' : '$w weeks ago');
          return SalesWeek(
            '$name · ${f.format(from)} – ${f.format(to)}',
            from,
            to,
            t.bills,
            t.net,
            t.sales,
            t.profit,
            chg(t.net, prev.net),
            w == 0,
          );
        }(),
    ];
    final soFar = today.difference(mon).inDays; // 0 = Monday
    _weekNow = [for (var i = 0; i < 7; i++) i <= soFar ? net(add(mon, i)) : null];
    _weekBefore = [for (var i = 0; i < 7; i++) net(add(mon, i - 7))];
    _weekBeforeSoFar = sum(add(mon, -7), add(today, -7)).net;
  }

  static String _hourLabel(int h) {
    final hh = h % 24;
    final suffix = hh < 12 ? 'am' : 'pm';
    final twelve = hh % 12 == 0 ? 12 : hh % 12;
    return '$twelve$suffix';
  }

  void clear() {
    _gen++;
    _summary = null;
    _previous = null;
    _trend = [];
    _payments = [];
    _topItems = [];
    _categories = [];
    _categoryProfit = {};
    _weeks = [];
    _weekNow = [];
    _weekBefore = [];
    _weekBeforeSoFar = 0;
    _loadedAt = null;
    _error = null;
    _noAccess = false;
    _loading = false;
    notifyListeners();
  }
}
