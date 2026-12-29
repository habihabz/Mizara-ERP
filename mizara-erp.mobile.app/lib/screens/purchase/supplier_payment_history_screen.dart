import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/services/api_service.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

String _key(Object? name) => '${name ?? ''}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
String _m(double v) => Fmt.money(v, compact: true);

/// One payment to a supplier, from Qbizo, an ERP payment entry or a purchase-money bill.
class SupplierPaymentRecord {
  SupplierPaymentRecord({required this.date, required this.supplier, required this.source, required this.mode,
      required this.paidFrom, required this.ref, required this.note, required this.amount, required this.posted});
  final String date, supplier, source, mode, paidFrom, ref, note;
  final double amount;
  /// ERP copy of a payment already keyed into Qbizo: listed only on request, never totalled.
  final bool posted;
}

class _Group {
  _Group(this.key, this.name);
  final String key, name;
  int n = 0;
  double cash = 0, bank = 0, pm = 0, other = 0, amount = 0;
  String last = '';
}

/// Supplier Payment History (same as the web page qbizo-supplier-payment-history): every payment made to a supplier in the
/// period — Qbizo payment vouchers (report "supplierPaymentHistory", with the cash / bank account it came from), payments
/// entered in the ERP and purchase-money bills — as a list, by supplier or by month. Opened from Supplier Payments.
class SupplierPaymentHistoryScreen extends StatefulWidget {
  const SupplierPaymentHistoryScreen({super.key});

  @override
  State<SupplierPaymentHistoryScreen> createState() => _SupplierPaymentHistoryScreenState();
}

class _SupplierPaymentHistoryScreenState extends State<SupplierPaymentHistoryScreen> {
  static final DateTime _start = DateTime(2026, 10, 1);
  static const _modes = ['All', 'Cash', 'Bank', 'Purchase money', 'Other'];
  DateTime _from = _start;
  DateTime _to = DateTime.now();
  bool _loading = true;
  bool _showPosted = false;
  String _mode = 'All';
  String _view = 'payments';
  String _search = '';
  String? _error;
  String? _warn;
  List<SupplierPaymentRecord> _rows = [];
  final _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<List<dynamic>?> _erp(String path) async {
    try {
      final r = await ApiService.post('/api/SupplierPayment/$path',
          body: {'shop': 0, 'status': '', 'from_date': Fmt.apiDate(_from), 'to_date': Fmt.apiDate(_to)});
      if (r.statusCode == 200) return jsonDecode(r.body) as List<dynamic>;
    } catch (_) {}
    return null;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _warn = null;
    });
    final out = <SupplierPaymentRecord>[];
    List<List<QbizoRow>>? sets;
    String? error;
    final erp = await Future.wait([_erp('getPayments'), _erp('getAdvancePayments')]);
    try {
      sets = await QbizoApi.report('supplierPaymentHistory', {'from': Fmt.apiDate(_from), 'to': Fmt.apiDate(_to)});
    } on QbizoFailed catch (e) {
      error = e.message;
    } on QbizoNoAccess {
      error = 'You do not have access to the shop till reports.';
    } catch (_) {
      error = 'Could not reach the server. Pull down to try again.';
    }
    for (final p in sets?.isNotEmpty == true ? sets![0] : const <QbizoRow>[]) {
      out.add(SupplierPaymentRecord(
        date: Fmt.str(p['date']), supplier: Fmt.str(p['supplier']), source: 'Qbizo',
        mode: Fmt.str(p['mode']).isEmpty ? 'Other' : Fmt.str(p['mode']), paidFrom: Fmt.str(p['paid_from']),
        ref: '${Fmt.str(p['voucher'])} ${Fmt.str(p['voucher_no'])}'.trim(), note: Fmt.str(p['narration']),
        amount: Fmt.toDouble(p['amount']), posted: false,
      ));
    }
    for (final e in erp[0] ?? const []) {
      final posted = Fmt.str(e['spm_posted_yn']) == 'Y';
      final bank = Fmt.str(e['spm_payment_mode']) == 'Bank';
      final shop = Fmt.str(e['shop_name']);
      final voucher = Fmt.str(e['spm_voucher_no']);
      out.add(SupplierPaymentRecord(
        date: Fmt.str(e['spm_date']), supplier: Fmt.str(e['spm_supplier_name']).trim(), source: 'Entered in ERP',
        mode: bank ? 'Bank' : 'Cash',
        paidFrom: bank ? (Fmt.str(e['account_name']).isEmpty ? 'Bank' : Fmt.str(e['account_name'])) : 'Cash box${shop.isEmpty ? '' : ' · $shop'}',
        ref: Fmt.str(e['spm_reference']), amount: Fmt.toDouble(e['spm_amount']), posted: posted,
        note: [Fmt.str(e['spm_remarks']), if (posted) 'posted in Qbizo${voucher.isEmpty ? '' : ' ($voucher)'}'].where((x) => x.isNotEmpty).join(' · '),
      ));
    }
    for (final b in erp[1] ?? const []) {
      final paid = Fmt.toDouble(b['paid_amount']);
      if (paid <= 0) continue;
      final posted = Fmt.str(b['posted_yn']) == 'Y';
      final person = Fmt.str(b['person']);
      final name = Fmt.str(b['supplier']).trim();
      out.add(SupplierPaymentRecord(
        date: Fmt.str(b['date']), supplier: name.isEmpty ? 'Supplier not named' : name, source: 'Purchase money', mode: 'Purchase money',
        paidFrom: person.isEmpty ? 'Purchase money' : 'Purchase money · $person',
        ref: 'Bill ${Fmt.str(b['bill_no']).isEmpty ? '-' : Fmt.str(b['bill_no'])} · #${Fmt.str(b['advance_id'])}',
        amount: paid, posted: posted,
        note: ['bill ${_m(Fmt.toDouble(b['bill_amount']))}', if (posted) 'posted in Qbizo'].join(' · '),
      ));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    if (!mounted) return;
    setState(() {
      _rows = out;
      _error = error;
      _warn = erp.any((x) => x == null) ? 'Some ERP payments could not be loaded: the list may be incomplete.' : null;
      _loading = false;
    });
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _from, end: _to),
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime.now(),
      helpText: 'Payment history period',
    );
    if (r == null) return;
    _from = r.start;
    _to = r.end;
    await _load();
  }

  List<SupplierPaymentRecord> get _filtered {
    final q = _search.trim().toLowerCase();
    return _rows.where((r) => (_showPosted || !r.posted) && (_mode == 'All' || r.mode == _mode)
        && (q.isEmpty || '${r.supplier} ${r.ref} ${r.paidFrom} ${r.note}'.toLowerCase().contains(q))).toList();
  }

  List<_Group> _groups(List<SupplierPaymentRecord> counted, bool byMonth) {
    final map = <String, _Group>{};
    for (final r in counted) {
      final ym = r.date.length >= 7 ? r.date.substring(0, 7) : r.date;
      final k = byMonth ? ym : _key(r.supplier);
      final g = map.putIfAbsent(k, () => _Group(k, byMonth ? _monthName(ym) : r.supplier));
      g.n++;
      g.amount += r.amount;
      switch (r.mode) {
        case 'Cash': g.cash += r.amount;
        case 'Bank': g.bank += r.amount;
        case 'Purchase money': g.pm += r.amount;
        default: g.other += r.amount;
      }
      if (r.date.compareTo(g.last) > 0) g.last = r.date;
    }
    final list = map.values.toList();
    list.sort(byMonth ? (a, b) => b.key.compareTo(a.key) : (a, b) => b.amount.compareTo(a.amount));
    return list;
  }

  String _monthName(String ym) {
    final d = DateTime.tryParse('$ym-01');
    if (d == null) return ym;
    const names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${names[d.month - 1]} ${d.year}';
  }

  void _openGroup(_Group g) {
    if (_view == 'month') {
      final y = int.parse(g.key.substring(0, 4)), m = int.parse(g.key.substring(5, 7));
      _from = DateTime(y, m, 1);
      final end = DateTime(y, m + 1, 0);
      _to = end.isAfter(DateTime.now()) ? DateTime.now() : end;
      setState(() => _view = 'payments');
      _load();
      return;
    }
    _searchCtl.text = g.name;
    setState(() {
      _search = g.name;
      _view = 'payments';
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final counted = rows.where((r) => !r.posted).toList();
    double sum(bool Function(SupplierPaymentRecord) f) => counted.where(f).fold(0.0, (t, r) => t + r.amount);
    final total = sum((_) => true);
    final suppliers = counted.map((r) => _key(r.supplier)).toSet().length;
    final hidden = _showPosted ? 0 : _rows.where((r) => r.posted).length;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Payment History'),
        actions: [
          IconButton(tooltip: 'Period', icon: const Icon(Icons.date_range_rounded), onPressed: _pickRange),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            InkWell(
              onTap: _pickRange,
              child: Text('${Fmt.day(_from)} – ${Fmt.day(_to)}  (change)', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            ),
            const SizedBox(height: 10),
            if (_loading && _rows.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else ...[
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Qbizo: $_error', style: const TextStyle(fontSize: 12, color: AppTheme.danger)),
                ),
              if (_warn != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_warn!, style: const TextStyle(fontSize: 11, color: AppTheme.warning)),
                ),
              _hero(total, counted.length, suppliers),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _chip('Cash', _m(sum((r) => r.mode == 'Cash'))),
                _chip('Bank', _m(sum((r) => r.mode == 'Bank'))),
                _chip('Purchase money', _m(sum((r) => r.mode == 'Purchase money'))),
                _chip('Not yet in Qbizo', _m(sum((r) => r.source != 'Qbizo'))),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _searchCtl,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Search supplier, reference or note',
                  border: const OutlineInputBorder(),
                  suffixIcon: _search.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchCtl.clear();
                            setState(() => _search = '');
                          }),
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final m in _modes)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(m == 'All' ? 'Any way' : m), selected: _mode == m, onSelected: (_) => setState(() => _mode = m)),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'payments', label: Text('Payments'), icon: Icon(Icons.list_rounded)),
                    ButtonSegment(value: 'supplier', label: Text('Supplier'), icon: Icon(Icons.local_shipping_rounded)),
                    ButtonSegment(value: 'month', label: Text('Month'), icon: Icon(Icons.calendar_month_rounded)),
                  ],
                  selected: {_view},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _view = s.first),
                ),
              ),
              const SizedBox(height: 6),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(_rows.isEmpty ? 'No supplier payments in this period.' : 'No payment matches the filter.',
                      textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
                )
              else if (_view == 'payments')
                for (final r in rows) _paymentRow(r)
              else
                for (final g in _groups(counted, _view == 'month')) _groupRow(g),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: Text(hidden > 0 ? '$hidden ERP copies of payments posted in Qbizo are hidden.' : 'ERP copies of posted payments are greyed and not totalled.',
                      style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                ),
                TextButton(onPressed: () => setState(() => _showPosted = !_showPosted), child: Text(_showPosted ? 'Hide them' : 'Show them')),
              ]),
              const Text(
                'Every payment to a supplier: payment vouchers in Qbizo (and bills paid at once), payments entered in the ERP and '
                'purchase-money bills. Tap a supplier or month to list its payments.',
                style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _hero(double total, int count, int suppliers) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Paid to suppliers', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(_m(total), style: const TextStyle(color: Color(0xFFE8CF9F), fontSize: 28, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 4),
        Text('$count payments · $suppliers suppliers', style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    ),
  );

  Widget _chip(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
        Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
      ],
    ),
  );

  Color _modeColor(String m) => switch (m) {
    'Cash' => AppTheme.success,
    'Bank' => AppTheme.primary,
    'Purchase money' => AppTheme.warning,
    _ => AppTheme.textMuted,
  };

  Widget _paymentRow(SupplierPaymentRecord r) => InkWell(
    onTap: () {
      _searchCtl.text = r.supplier;
      setState(() => _search = r.supplier);
    },
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.supplier, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: r.posted ? AppTheme.textMuted : AppTheme.textPrimary)),
                Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(Fmt.day(r.date), style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: _modeColor(r.mode).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                    child: Text(r.mode, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _modeColor(r.mode))),
                  ),
                  Text(r.source, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                ]),
                Text([r.paidFrom, r.ref].where((x) => x.isNotEmpty).join(' · '), style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                if (r.note.isNotEmpty) Text(r.note, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(_m(r.amount),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: r.posted ? AppTheme.textMuted : AppTheme.primary,
                decoration: r.posted ? TextDecoration.lineThrough : null,
              )),
        ],
      ),
    ),
  );

  Widget _groupRow(_Group g) {
    final parts = [
      if (g.cash > 0) 'Cash ${_m(g.cash)}',
      if (g.bank > 0) 'Bank ${_m(g.bank)}',
      if (g.pm > 0) 'Purchase money ${_m(g.pm)}',
      if (g.other > 0) 'Other ${_m(g.other)}',
    ];
    return InkWell(
      onTap: () => _openGroup(g),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              Text('${g.n} payment${g.n == 1 ? '' : 's'}${_view == 'supplier' ? ' · last ${Fmt.day(g.last)}' : ''}',
                  style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              if (parts.isNotEmpty) Text(parts.join(' · '), style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(_m(g.amount), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.primary)),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
        ]),
      ),
    );
  }
}
