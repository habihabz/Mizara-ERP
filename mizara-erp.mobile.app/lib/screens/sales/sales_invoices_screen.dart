import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

String _m(double v, {bool exact = false}) => v < 0 ? '−${Fmt.money(-v, compact: !exact)}' : Fmt.money(v, compact: !exact);

/// One sales bill from Qbizo report "salesInvoices".
class SalesInvoice {
  SalesInvoice(QbizoRow r)
      : id = Fmt.toInt(r['id']),
        billNo = Fmt.str(r['bill_no']),
        date = Fmt.str(r['date']),
        time = Fmt.str(r['time']),
        created = Fmt.str(r['created']),
        modified = Fmt.str(r['modified']),
        createdBy = Fmt.str(r['created_by']),
        modifiedBy = Fmt.str(r['modified_by']),
        status = Fmt.str(r['status']),
        qty = Fmt.toDouble(r['qty']),
        discount = Fmt.toDouble(r['discount']),
        billDiscount = Fmt.toDouble(r['bill_discount']),
        total = Fmt.toDouble(r['total']),
        cost = Fmt.toDouble(r['cost']),
        gp = Fmt.toDouble(r['gp']),
        gpPct = r['gp_pct'] == null ? null : Fmt.toDouble(r['gp_pct']),
        cash = Fmt.toDouble(r['cash']),
        bank = Fmt.toDouble(r['bank']),
        credit = Fmt.toDouble(r['credit']),
        paidBy = Fmt.str(r['paid_by']),
        payType = Fmt.str(r['pay_type']),
        customer = Fmt.str(r['customer']),
        mobile = Fmt.str(r['mobile']),
        address = Fmt.str(r['address']),
        remarks = Fmt.str(r['remarks']);
  final int id;
  final String billNo, date, time, created, modified, createdBy, modifiedBy, status, paidBy, payType, customer, mobile, address, remarks;
  final double qty, discount, billDiscount, total, cost, gp, cash, bank, credit;
  final double? gpPct;
  bool get deleted => status == 'Deleted';
  bool get walkIn => customer.isEmpty;
}

enum _Preset {
  today('Today'),
  yesterday('Yesterday'),
  week('This week'),
  lastWeek('Last week'),
  month('This month'),
  lastMonth('Last month'),
  year('This year'),
  lastYear('Last year'),
  custom('Custom');

  const _Preset(this.label);
  final String label;
}

/// Sales Invoice Analysis (same as the web page qbizo-sales-invoices): every bill in the period from Qbizo — deleted bills
/// highlighted and never totalled — with created date-time and user, payment type and amounts, discount, GP and customer.
/// Period presets today … last year. Tap a bill for its items. Opened from the Sales tab.
class SalesInvoicesScreen extends StatefulWidget {
  const SalesInvoicesScreen({super.key});

  @override
  State<SalesInvoicesScreen> createState() => _SalesInvoicesScreenState();
}

class _SalesInvoicesScreenState extends State<SalesInvoicesScreen> with WidgetsBindingObserver {
  Timer? _auto;
  DateTime? _loadedAt;
  _Preset _preset = _Preset.today;
  late DateTime _from, _to;
  bool _loading = true;
  String? _error;
  List<SalesInvoice> _rows = [];
  String _status = 'All';
  String _pay = 'All';
  String _search = '';

  static const _statuses = ['All', 'Deleted', 'Edited', 'Live'];
  static const _pays = ['All', 'Cash', 'Bank', 'Cash + Bank', 'Credit', 'Other'];

  @override
  void initState() {
    super.initState();
    _setPreset(_Preset.today, load: false);
    _load();
    WidgetsBinding.instance.addObserver(this);
    // A period that reaches today is read again every minute while this screen is open.
    _auto = Timer.periodic(const Duration(minutes: 1), (_) => _autoTick());
  }

  @override
  void dispose() {
    _auto?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _autoTick();
  }

  bool get _reachesToday {
    final now = DateTime.now();
    return !_to.isBefore(DateTime(now.year, now.month, now.day));
  }

  void _autoTick() {
    if (!mounted || _loading || !_reachesToday) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    if (ModalRoute.of(context)?.isCurrent == false) return; // a bill is open on top
    _load(silent: true);
  }

  void _setPreset(_Preset p, {bool load = true}) {
    final now = DateTime.now();
    final t = DateTime(now.year, now.month, now.day);
    final monday = t.subtract(Duration(days: t.weekday - 1));
    DateTime f = t, e = t;
    switch (p) {
      case _Preset.yesterday:
        f = e = t.subtract(const Duration(days: 1));
      case _Preset.week:
        f = monday;
      case _Preset.lastWeek:
        f = monday.subtract(const Duration(days: 7));
        e = monday.subtract(const Duration(days: 1));
      case _Preset.month:
        f = DateTime(t.year, t.month, 1);
      case _Preset.lastMonth:
        f = DateTime(t.year, t.month - 1, 1);
        e = DateTime(t.year, t.month, 0);
      case _Preset.year:
        f = DateTime(t.year, 1, 1);
      case _Preset.lastYear:
        f = DateTime(t.year - 1, 1, 1);
        e = DateTime(t.year - 1, 12, 31);
      case _Preset.today:
      case _Preset.custom:
        break;
    }
    _preset = p;
    _from = f;
    _to = e;
    if (load) _load();
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _from, end: _to),
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime.now(),
      helpText: 'Invoices period',
    );
    if (r == null) return;
    _preset = _Preset.custom;
    _from = r.start;
    _to = r.end;
    await _load();
  }

  /// silent = the minute auto refresh: the list stays until the new one arrives, and a failure keeps it as it was.
  Future<void> _load({bool silent = false}) async {
    setState(() {
      _loading = true;
      if (!silent) _error = null;
    });
    String? error;
    try {
      final rows = await QbizoApi.rows('salesInvoices', {'from': Fmt.apiDate(_from), 'to': Fmt.apiDate(_to)});
      if (!mounted) return;
      setState(() {
        _rows = rows.map(SalesInvoice.new).toList();
        _error = null;
        _loadedAt = DateTime.now();
      });
    } on QbizoFailed catch (e) {
      error = e.message;
    } on QbizoNoAccess {
      error = 'You do not have access to the sales reports.';
    } catch (_) {
      error = 'Could not reach the server. Pull down to try again.';
    }
    if (!mounted) return;
    setState(() {
      if (error != null && !silent) _error = error;
      _loading = false;
    });
  }

  String get _periodLabel => _from == _to ? Fmt.day(_from) : '${Fmt.day(_from)} – ${Fmt.day(_to)}';

  /// Bills matching status and search, before the paid-by button.
  List<SalesInvoice> get _base {
    final q = _search.trim().toLowerCase();
    return _rows.where((r) => (_status == 'All' || r.status == _status)
        && (q.isEmpty || '${r.billNo} ${r.customer} ${r.mobile} ${r.createdBy} ${r.paidBy}'.toLowerCase().contains(q))).toList();
  }

  @override
  Widget build(BuildContext context) {
    final base = _base;
    final rows = base.where((r) => _pay == 'All' || r.payType == _pay).toList();
    // paid-by buttons: bills and sales per payment type (deleted bills not counted); empty types hidden
    final payStats = [
      for (final p in _pays)
        (p: p, list: base.where((r) => !r.deleted && (p == 'All' || r.payType == p)).toList()),
    ].where((x) => x.p == 'All' || x.list.isNotEmpty || x.p == _pay).toList();
    final live = rows.where((r) => !r.deleted).toList();
    final del = rows.where((r) => r.deleted).toList();
    double sum(double Function(SalesInvoice) f) => live.fold(0.0, (t, r) => t + f(r));
    final sales = sum((r) => r.total), gp = sum((r) => r.gp);
    final header = <Widget>[
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final p in _Preset.values.where((p) => p != _Preset.custom))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(label: Text(p.label), selected: _preset == p, onSelected: (_) => _setPreset(p)),
            ),
          ActionChip(avatar: const Icon(Icons.date_range_rounded, size: 16), label: Text(_preset == _Preset.custom ? _periodLabel : 'Dates'), onPressed: _pickRange),
        ]),
      ),
      const SizedBox(height: 4),
      Text(
        [
          '$_periodLabel · ${rows.length} bills',
          if (_loadedAt != null) 'updated ${DateFormat('hh:mm:ss a').format(_loadedAt!)}${_reachesToday ? ' · auto every minute' : ''}',
        ].join(' · '),
        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
      ),
      const SizedBox(height: 10),
      if (_loading && _rows.isEmpty)
        const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
      else if (_error != null)
        Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)))
      else ...[
        _hero(sales, gp, live.length),
        const SizedBox(height: 10),
        const Text('PAID BY', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppTheme.textMuted, letterSpacing: .6)),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final x in payStats)
              _payButton(x.p, x.list.fold(0.0, (t, r) => t + r.total), x.list.length),
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip('Discount', _m(sum((r) => r.discount))),
          _chip('Cash', _m(sum((r) => r.cash))),
          _chip('Bank / UPI', _m(sum((r) => r.bank))),
          if (sum((r) => r.credit) > 0) _chip('Credit', _m(sum((r) => r.credit))),
          _chip('Deleted', '${del.length} · ${_m(del.fold(0.0, (t, r) => t + r.total))}', danger: del.isNotEmpty),
          _chip('Edited', '${live.where((r) => r.status == 'Edited').length}'),
        ]),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded), hintText: 'Bill no, customer, mobile', border: OutlineInputBorder()),
          onChanged: (v) => setState(() => _search = v),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final s in _statuses)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  label: Text(s == 'All' ? 'All bills' : s),
                  selected: _status == s,
                  selectedColor: s == 'Deleted' ? const Color(0xFFFDE2E1) : null,
                  onSelected: (_) => setState(() => _status = s),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(_rows.isEmpty ? 'No bills in $_periodLabel.' : 'No bill matches the filter.',
                textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
          ),
      ],
    ];
    final showBills = !(_loading && _rows.isEmpty) && _error == null;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Sales Invoices'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load)],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: header.length + (showBills ? rows.length + 1 : 0),
          itemBuilder: (_, i) {
            if (i < header.length) return header[i];
            final j = i - header.length;
            if (j == rows.length) {
              return const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Deleted bills (red) are never counted. GP = bill total − cost of the items. Bill date can be the day before when a bill '
                    'is keyed in after midnight: the time it was keyed in is shown on each bill.', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
              );
            }
            return _billTile(rows[j]);
          },
        ),
      ),
    );
  }

  Widget _hero(double sales, double gp, int bills) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sales', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(_m(sales), style: const TextStyle(color: Color(0xFFE8CF9F), fontSize: 26, fontWeight: FontWeight.w900)),
          ),
          Text('$bills bills${bills > 0 ? ' · avg ${_m(sales / bills)}' : ''}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('Gross profit', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(_m(gp), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          ),
          Text('GP ${sales != 0 ? (gp * 100 / sales).toStringAsFixed(1) : '0'}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
      ),
    ]),
  );

  /// One paid-by button: payment type, sales and bills; selected = filled green. Tap again on a type to go back to all.
  Widget _payButton(String p, double total, int n) {
    final on = _pay == p;
    final c = p == 'All' ? AppTheme.primary : _payColor(p);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? const Color(0xFF07533D) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _pay = on && p != 'All' ? 'All' : p),
          child: Container(
            constraints: const BoxConstraints(minWidth: 104),
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border(
                left: BorderSide(color: on ? const Color(0xFF07533D) : c, width: 4),
                top: BorderSide(color: on ? const Color(0xFF07533D) : AppTheme.border),
                right: BorderSide(color: on ? const Color(0xFF07533D) : AppTheme.border),
                bottom: BorderSide(color: on ? const Color(0xFF07533D) : AppTheme.border),
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(p == 'All' ? 'All payments' : p, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? Colors.white : AppTheme.textSecondary)),
              Text(_m(total), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: on ? Colors.white : const Color(0xFF07533D))),
              Text('$n bills', style: TextStyle(fontSize: 11, color: on ? Colors.white70 : AppTheme.textMuted)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, String value, {bool danger = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: danger ? const Color(0xFFFFF5F5) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: danger ? const Color(0xFFF1B0AD) : AppTheme.border),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
      Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: danger ? AppTheme.danger : AppTheme.textPrimary)),
    ]),
  );

  static Color _payColor(String p) => switch (p) {
    'Cash' => AppTheme.success,
    'Bank' => AppTheme.primary,
    'Credit' => AppTheme.danger,
    'Cash + Bank' => const Color(0xFF0E7490),
    _ => AppTheme.textMuted,
  };

  static Widget _tag(String text, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
    child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c)),
  );

  static String _stamp(String s) {
    final d = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    return d == null ? s : '${Fmt.day(d)} ${s.length >= 16 ? s.substring(11, 16) : ''}';
  }

  Widget _billTile(SalesInvoice b) {
    final strike = b.deleted ? TextDecoration.lineThrough : null;
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SalesInvoiceDetailScreen(bill: b))),
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: b.deleted ? const Color(0xFFFDE2E1) : (b.status == 'Edited' ? const Color(0xFFFFF8E1) : Colors.white),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: b.deleted ? const Color(0xFFF1B0AD) : AppTheme.border),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('Bill ${b.billNo}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, decoration: strike,
                    color: b.deleted ? AppTheme.danger : AppTheme.textPrimary)),
                if (b.status != 'Live') _tag(b.status, b.deleted ? AppTheme.danger : AppTheme.warning),
                _tag(b.payType, _payColor(b.payType)),
              ]),
              Text(b.walkIn ? 'Walk-in' : [b.customer, b.mobile].where((x) => x.isNotEmpty).join(' · '),
                  style: TextStyle(fontSize: 12, color: b.walkIn ? AppTheme.textMuted : AppTheme.textPrimary, fontWeight: b.walkIn ? FontWeight.w400 : FontWeight.w600)),
              Text('${Fmt.day(b.date)} ${b.time} · keyed in ${_stamp(b.created)}${b.createdBy.isEmpty ? '' : ' by ${b.createdBy}'}',
                  style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_m(b.total, exact: true), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, decoration: strike,
                color: b.deleted ? AppTheme.danger : AppTheme.primary)),
            Text('GP ${_m(b.gp, exact: true)}${b.gpPct == null ? '' : ' · ${b.gpPct!.toStringAsFixed(1)}%'}',
                style: TextStyle(fontSize: 11, color: b.gp < 0 ? AppTheme.danger : AppTheme.success, fontWeight: FontWeight.w600)),
            if (b.discount > 0) Text('Disc ${_m(b.discount, exact: true)}', style: const TextStyle(fontSize: 11, color: AppTheme.warning, fontWeight: FontWeight.w600)),
          ]),
        ]),
      ),
    );
  }
}

/// One bill: header (customer, payment, created / changed, totals) and its items ("salesInvoiceLines", deleted bills too).
class SalesInvoiceDetailScreen extends StatefulWidget {
  const SalesInvoiceDetailScreen({super.key, required this.bill});
  final SalesInvoice bill;

  @override
  State<SalesInvoiceDetailScreen> createState() => _SalesInvoiceDetailScreenState();
}

class _SalesInvoiceDetailScreenState extends State<SalesInvoiceDetailScreen> {
  bool _loading = true;
  String? _error;
  List<QbizoRow> _lines = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await QbizoApi.rows('salesInvoiceLines', {'id': widget.bill.id});
      if (mounted) setState(() => _lines = rows);
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not load the items.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _row(String label, String value, {Color? color, bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 92, child: Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted))),
      Expanded(child: Text(value, style: TextStyle(fontSize: 13, color: color ?? AppTheme.textPrimary, fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    final pays = [
      if (b.cash > 0) 'Cash ${_m(b.cash, exact: true)}',
      if (b.bank > 0) 'Bank ${_m(b.bank, exact: true)}',
      if (b.credit > 0) 'Credit ${_m(b.credit, exact: true)}',
    ];
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text('Bill ${b.billNo}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (b.deleted)
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: const Color(0xFFFDE2E1), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFF1B0AD))),
              child: const Row(children: [
                Icon(Icons.delete_outline_rounded, color: AppTheme.danger, size: 18),
                SizedBox(width: 8),
                Expanded(child: Text('This bill was deleted in Qbizo and is not counted in sales.', style: TextStyle(color: AppTheme.danger, fontSize: 12, fontWeight: FontWeight.w600))),
              ]),
            ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
            child: Column(children: [
              _row('Status', b.status, color: b.deleted ? AppTheme.danger : (b.status == 'Edited' ? AppTheme.warning : AppTheme.success), bold: true),
              _row('Bill date', '${Fmt.day(b.date)} ${b.time}'),
              _row('Keyed in', '${_SalesInvoicesScreenState._stamp(b.created)}${b.createdBy.isEmpty ? '' : ' by ${b.createdBy}'}'),
              if (b.modified.isNotEmpty) _row('Changed', '${_SalesInvoicesScreenState._stamp(b.modified)}${b.modifiedBy.isEmpty ? '' : ' by ${b.modifiedBy}'}'),
              _row('Customer', b.walkIn ? 'Walk-in' : b.customer, bold: !b.walkIn),
              if (b.mobile.isNotEmpty) _row('Mobile', b.mobile),
              if (b.address.isNotEmpty) _row('Address', b.address),
              _row('Paid by', '${b.payType}${b.paidBy.isEmpty ? '' : ' (${b.paidBy})'}'),
              if (pays.isNotEmpty) _row('Amounts', pays.join(' · ')),
              const Divider(),
              _row('Pieces', Fmt.qty(b.qty)),
              if (b.discount > 0) _row('Discount', '${_m(b.discount, exact: true)}${b.billDiscount > 0 ? ' (bill ${_m(b.billDiscount, exact: true)})' : ''}', color: AppTheme.warning, bold: true),
              _row('Total', _m(b.total, exact: true), color: AppTheme.primary, bold: true),
              _row('Cost', _m(b.cost, exact: true)),
              _row('GP', '${_m(b.gp, exact: true)}${b.gpPct == null ? '' : ' · ${b.gpPct!.toStringAsFixed(1)}%'}', color: b.gp < 0 ? AppTheme.danger : AppTheme.success, bold: true),
              if (b.remarks.isNotEmpty) _row('Remarks', b.remarks),
            ]),
          ),
          const SizedBox(height: 14),
          const Text('ITEMS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppTheme.textMuted, letterSpacing: .6)),
          const SizedBox(height: 6),
          if (_loading)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Text(_error!, style: const TextStyle(color: AppTheme.danger))
          else
            for (final l in _lines)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(Fmt.str(l['item']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text('${Fmt.str(l['code'])} · ${Fmt.qty(l['qty'])} × ${_m(Fmt.toDouble(l['price']), exact: true)}'
                          '${Fmt.toDouble(l['discount']) > 0 ? ' · disc ${_m(Fmt.toDouble(l['discount']), exact: true)}' : ''}',
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(_m(Fmt.toDouble(l['total']), exact: true), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    Text('GP ${_m(Fmt.toDouble(l['gp']), exact: true)}${l['gp_pct'] == null ? '' : ' · ${Fmt.toDouble(l['gp_pct']).toStringAsFixed(1)}%'}',
                        style: TextStyle(fontSize: 11, color: Fmt.toDouble(l['gp']) < 0 ? AppTheme.danger : AppTheme.success)),
                  ]),
                ]),
              ),
        ],
      ),
    );
  }
}
