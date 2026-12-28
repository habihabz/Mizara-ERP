import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

/// Business ledger (Qbizo report "ledger"; same as the web Offline ERP > Business Ledger): from the shop's opening date
/// (15 Nov 2026; stock bought before it is the opening stock) — purchases and sales since, the difference, expenses by
/// account, what is left, cash + bank balance now, what is owed to suppliers, cost of goods sold and profit. Month by
/// month below. Opened from Cash & Bank (key `cash_bank`).
class BusinessLedgerScreen extends StatefulWidget {
  const BusinessLedgerScreen({super.key});

  @override
  State<BusinessLedgerScreen> createState() => _BusinessLedgerScreenState();
}

class _BusinessLedgerScreenState extends State<BusinessLedgerScreen> {
  static final DateTime _opening = DateTime(2026, 11, 15);
  static final DateFormat _day = DateFormat('dd MMM yyyy');
  static final DateFormat _month = DateFormat('MMMM yyyy');

  DateTime _from = _opening;
  bool _loading = true;
  String? _error;
  QbizoRow? _s;
  List<QbizoRow> _expenses = [];
  List<QbizoRow> _months = [];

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
      final now = DateTime.now();
      final sets = await QbizoApi.report('ledger', {'from': Fmt.apiDate(_from), 'to': Fmt.apiDate(DateTime(now.year, now.month, now.day))});
      _s = sets.isNotEmpty && sets[0].isNotEmpty ? sets[0].first : null;
      _expenses = sets.length > 1 ? sets[1] : [];
      _months = sets.length > 2 ? sets[2] : [];
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop accounts (needs the Cash & Bank screen).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickFrom() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _from,
      firstDate: DateTime(2026, 1, 1),
      lastDate: DateTime.now(),
      helpText: 'Shop opening date',
    );
    if (d == null) return;
    _from = d;
    await _load();
  }

  double _n(String k) => Fmt.toDouble(_s?[k]);

  String _m(double v) => v < 0 ? '−${Fmt.money(-v, compact: true)}' : Fmt.money(v, compact: true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Business Ledger'),
        actions: [
          IconButton(tooltip: 'Opening date', icon: const Icon(Icons.event_rounded), onPressed: _pickFrom),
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
              onTap: _pickFrom,
              child: Text('Since the shop opened on ${_day.format(_from)} (stock before it = opening stock)  (change)',
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            ),
            const SizedBox(height: 10),
            if (_loading && _s == null)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
              )
            else if (_s != null) ..._body(),
          ],
        ),
      ),
    );
  }

  List<Widget> _body() {
    final sales = _n('sales'), purchases = _n('purchases'), expenses = _n('expenses');
    final diff = sales - purchases, left = diff - expenses;
    final balance = _n('cash_now') + _n('bank_now');
    final cogs = _n('opening_stock') + purchases - _n('stock_now');
    final gross = sales - cogs, net = gross - expenses;
    final worth = balance + _n('stock_now') + _n('receivable_now') - _n('payable_now');
    return [
      _hero(balance),
      const SizedBox(height: 12),
      _card('SALES AND PURCHASES', [
        _row('Sales since opening', _m(sales)),
        _row('− Purchases since opening', _m(purchases)),
        _row('Difference (sales − purchases)', _m(diff), bold: true, neg: diff < 0, line: true),
        _row('− Expenses', _m(expenses)),
        _row('Left after expenses', _m(left), bold: true, big: true, neg: left < 0, line: true),
      ]),
      const SizedBox(height: 12),
      _card('BALANCE NOW (QBIZO ACCOUNTS)', [
        _row('Cash in hand', _m(_n('cash_now'))),
        _row('+ Bank', _m(_n('bank_now'))),
        _row('Cash + bank', _m(balance), bold: true, big: true, line: true),
        _row('Owed to suppliers (unpaid)', _m(_n('payable_now')), color: AppTheme.danger),
        if (_n('receivable_now') != 0) _row('Due from customers', _m(_n('receivable_now'))),
        if (_n('capital_in') != 0) _row('Capital put in since opening', _m(_n('capital_in'))),
      ]),
      const SizedBox(height: 12),
      _card('WHAT THE SHOP HOLDS NOW', [
        _row('Cash + bank', _m(balance)),
        _row('+ Current stock value at cost (${Fmt.qty(_s?['stock_pieces'])} pcs)', _m(_n('stock_now'))),
        _row('= Cash, bank and stock', _m(balance + _n('stock_now')), bold: true, line: true),
        if (_n('receivable_now') != 0) _row('+ Due from customers', _m(_n('receivable_now'))),
        _row('− Owed to suppliers', _m(_n('payable_now'))),
        _row('Net worth now', _m(worth), bold: true, big: true, neg: worth < 0, line: true),
        _row('Same stock at MRP', _m(_n('stock_now_mrp')), color: AppTheme.textSecondary),
      ]),
      const SizedBox(height: 12),
      _card('STOCK AND PROFIT', [
        _row('Opening stock (${_day.format(_from)})', _m(_n('opening_stock'))),
        _row('+ Purchases since', _m(purchases)),
        _row('− Stock now (${Fmt.qty(_s?['stock_pieces'])} pcs)', _m(_n('stock_now'))),
        _row('= Cost of goods sold', _m(cogs), bold: true, line: true),
        _row('Gross profit${sales > 0 ? ' (${(gross * 100 / sales).toStringAsFixed(1)}%)' : ''}', _m(gross)),
        _row('Net profit (after expenses)', _m(net), bold: true, big: true, neg: net < 0, line: true),
      ]),
      const SizedBox(height: 12),
      _card('EXPENSES', [
        if (_expenses.isEmpty) const Text('No expenses entered in Qbizo.', style: TextStyle(color: AppTheme.textSecondary)),
        for (final e in _expenses) _row('${Fmt.str(e['account'])}  ·  ${Fmt.toInt(e['entries'])}', _m(Fmt.toDouble(e['amount']))),
        if (_expenses.isNotEmpty) _row('Total', _m(expenses), bold: true, line: true),
      ]),
      const SizedBox(height: 12),
      _card('MONTH BY MONTH', [
        for (final m in _months) _monthRow(m),
      ]),
      const SizedBox(height: 10),
      const Text(
        'From Qbizo accounts: sales = income accounts, purchases = the Purchase account, expenses = all other expense accounts '
        '(sales discount included). Stock at cost, Damage warehouse left out. "Left after expenses" is not the cash: supplier '
        'bills not yet paid stay in cash / bank.',
        style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
      ),
    ];
  }

  Widget _hero(double balance) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Actual balance now', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(_m(balance), style: const TextStyle(color: Color(0xFFE8CF9F), fontSize: 28, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 6),
        Text('cash ${_m(_n('cash_now'))} + bank ${_m(_n('bank_now'))} · stock ${_m(_n('stock_now'))} at cost (${_m(_n('stock_now_mrp'))} at MRP)',
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    ),
  );

  Widget _card(String title, List<Widget> rows) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: AppTheme.textSecondary)),
        const SizedBox(height: 8),
        ...rows,
      ],
    ),
  );

  Widget _row(String label, String value, {bool bold = false, bool big = false, bool neg = false, bool line = false, Color? color}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 5),
    decoration: line ? const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))) : null,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label,
              style: TextStyle(fontSize: big ? 14 : 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: AppTheme.textPrimary)),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: big ? 15 : 13,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color ?? (neg ? AppTheme.danger : bold ? AppTheme.primary : AppTheme.textPrimary),
          ),
        ),
      ],
    ),
  );

  Widget _monthRow(QbizoRow m) {
    final sales = Fmt.toDouble(m['sales']), purchases = Fmt.toDouble(m['purchases']), expenses = Fmt.toDouble(m['expenses']);
    final left = sales - purchases - expenses;
    final d = DateTime.tryParse('${Fmt.str(m['month'])}-01');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(d == null ? Fmt.str(m['month']) : _month.format(d),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              ),
              Text(_m(left), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: left < 0 ? AppTheme.danger : AppTheme.primary)),
            ],
          ),
          Text('Sales ${_m(sales)} · purchases ${_m(purchases)} · expenses ${_m(expenses)}',
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
        ],
      ),
    );
  }
}
