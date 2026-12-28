import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/dashboard_provider.dart';
import 'business_ledger_screen.dart';
import '../purchase/supplier_payments_screen.dart';
import '../../widgets/kpi.dart';

/// Cash & Bank: money in the cash box and the bank as the till (Qbizo) books it — cash / UPI / card sales,
/// returns and the expenses entered there (Qbizo report "cashBank") — plus the ERP bank accounts and the
/// purchase money still out (ERP).
class CashBankScreen extends StatefulWidget {
  const CashBankScreen({super.key});

  @override
  State<CashBankScreen> createState() => _CashBankScreenState();
}

class _CashBankScreenState extends State<CashBankScreen> {
  bool _loading = true;
  String? _error;
  List<QbizoRow> _books = [];
  List<QbizoRow> _days = [];
  List<QbizoRow> _entries = [];
  List<Map<String, dynamic>> _erpBanks = [];
  DateTime? _loadedAt;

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
    final erp = _loadErpBanks();
    try {
      final sets = await QbizoApi.report('cashBank', {});
      _books = sets.isNotEmpty ? sets[0] : [];
      _days = sets.length > 1 ? sets[1] : [];
      _entries = sets.length > 2 ? sets[2] : [];
      _loadedAt = DateTime.now();
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs an Offline ERP menu).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    _erpBanks = await erp;
    if (mounted) setState(() => _loading = false);
  }

  Future<List<Map<String, dynamic>>> _loadErpBanks() async {
    try {
      final res = await ApiService.post(ApiConstants.bankAccountsEndpoint, body: 0);
      if (res.statusCode != 200) return [];
      return (jsonDecode(res.body) as List)
          .map((e) => Map<String, dynamic>.from(e))
          .where((a) => Fmt.str(a['ba_active_yn']) != 'N')
          .toList();
    } catch (_) {
      return [];
    }
  }

  double _sum(String kind, String field) =>
      _books.where((b) => Fmt.str(b['kind']) == kind).fold(0.0, (s, b) => s + Fmt.toDouble(b[field]));

  @override
  Widget build(BuildContext context) {
    final d = context.watch<DashboardProvider>().data;
    final paOut = d == null ? 0.0 : Fmt.toDouble(d['md_pa_open_balance']);
    final paCount = d == null ? 0 : Fmt.toInt(d['md_pa_open_count']);
    final cash = _sum('Cash', 'balance');
    final bank = _sum('Bank', 'balance');

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Cash & Bank'),
        actions: [
          IconButton(
            tooltip: 'Supplier payments',
            icon: const Icon(Icons.payments_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SupplierPaymentsScreen())),
          ),
          IconButton(
            tooltip: 'Business ledger',
            icon: const Icon(Icons.menu_book_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BusinessLedgerScreen())),
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (_loading && _books.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else ...[
              if (_error != null) _banner(_error!),
              if (_books.isNotEmpty) ...[
                _total(cash + bank),
                const SizedBox(height: 14),
                for (final b in _books) _book(b),
              ],
              if (_erpBanks.isNotEmpty || paOut > 0) ...[
                const SizedBox(height: 8),
                const KpiHeader('IN THE ERP'),
                if (paOut > 0)
                  _line(Icons.shopping_bag_rounded, AppTheme.warning, 'Purchase money still out',
                      '$paCount open ${paCount == 1 ? 'entry' : 'entries'} · not yet settled', Fmt.money(paOut)),
                for (final a in _erpBanks)
                  _line(
                    Icons.account_balance_rounded,
                    AppTheme.accent,
                    Fmt.str(a['ba_name']),
                    [
                      Fmt.str(a['ba_type']),
                      if (Fmt.str(a['ba_shop_name']).isNotEmpty) Fmt.str(a['ba_shop_name']),
                      if (a['ba_balance_date'] != null)
                        'counted ${Fmt.money(a['ba_current_balance'])} on ${Fmt.day(a['ba_balance_date'])}',
                    ].join(' · '),
                    Fmt.money(a['ba_ledger_balance']),
                  ),
              ],
              if (_days.isNotEmpty) _daysTable(),
              if (_entries.isNotEmpty) _entriesList(),
              if (_loadedAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'As recorded in the till (Qbizo) · updated ${DateFormat('hh:mm a').format(_loadedAt!)}. '
                    'Cash taken out or deposited without an entry in Qbizo is not included.',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _total(double total) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cash + bank now',
                style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(Fmt.money(total),
                  style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 6),
            Text(
              'Today: in ${Fmt.money(_sum('Cash', 'today_in') + _sum('Bank', 'today_in'))} · '
              'out ${Fmt.money(_sum('Cash', 'today_out') + _sum('Bank', 'today_out'))}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      );

  Widget _book(QbizoRow b) {
    final isCash = Fmt.str(b['kind']) == 'Cash';
    final color = isCash ? AppTheme.primaryDark : AppTheme.info;
    final balance = Fmt.toDouble(b['balance']);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(isCash ? Icons.payments_rounded : Icons.account_balance_rounded, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isCash ? 'Cash in the cash box' : 'Bank (UPI / card)',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                    Text(Fmt.str(b['account']), style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                  ],
                ),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(Fmt.money(balance),
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: balance < 0 ? AppTheme.danger : AppTheme.textPrimary)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _pill('Opening today', Fmt.money(b['opening_today'])),
              _pill('In today', '+${Fmt.money(b['today_in'])}', color: AppTheme.success),
              _pill('Out today', '−${Fmt.money(b['today_out'])}', color: AppTheme.danger),
              _pill('This month', '+${Fmt.money(b['month_in'], compact: true)} / −${Fmt.money(b['month_out'], compact: true)}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, String value, {Color color = AppTheme.textPrimary}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: AppTheme.background, borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
            Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );

  Widget _line(IconData icon, Color color, String title, String sub, String amount) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  if (sub.isNotEmpty)
                    Text(sub, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(amount, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          ],
        ),
      );

  Widget _daysTable() {
    const h = TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary);
    const c = TextStyle(fontSize: 12, color: AppTheme.textPrimary);
    Widget cell(String t, {TextStyle style = c, TextAlign align = TextAlign.right}) =>
        Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(t, textAlign: align, style: style));
    String m(dynamic v) => Fmt.toDouble(v) == 0 ? '–' : Fmt.money(v, compact: true);
    return _card('LAST 14 DAYS', [
      Table(
        columnWidths: const {0: FlexColumnWidth(1.3)},
        children: [
          TableRow(children: [
            cell('Day', style: h, align: TextAlign.left),
            cell('Cash in', style: h),
            cell('Cash out', style: h),
            cell('Bank in', style: h),
            cell('Bank out', style: h),
          ]),
          for (final r in _days)
            TableRow(children: [
              cell(DateFormat('dd MMM').format(Fmt.date(r['date']) ?? DateTime.now()), align: TextAlign.left),
              cell(m(r['cash_in'])),
              cell(m(r['cash_out']), style: c.copyWith(color: AppTheme.danger)),
              cell(m(r['bank_in'])),
              cell(m(r['bank_out']), style: c.copyWith(color: AppTheme.danger)),
            ]),
        ],
      ),
    ]);
  }

  Widget _entriesList() => _card('LATEST EXPENSES, RETURNS & TRANSFERS', [
        for (final e in _entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Icon(Fmt.str(e['kind']) == 'Cash' ? Icons.payments_outlined : Icons.account_balance_outlined,
                    size: 16, color: AppTheme.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        Fmt.str(e['other']).isEmpty ? _type(e['type']) : Fmt.str(e['other']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        [
                          _stamp(e['date']),
                          _type(e['type']),
                          Fmt.str(e['kind']),
                          if (Fmt.str(e['note']).isNotEmpty) Fmt.str(e['note']),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${Fmt.toDouble(e['amount']) >= 0 ? '+' : '−'}${Fmt.money(Fmt.toDouble(e['amount']).abs())}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Fmt.toDouble(e['amount']) >= 0 ? AppTheme.success : AppTheme.danger,
                  ),
                ),
              ],
            ),
          ),
      ]);

  Widget _card(String title, List<Widget> children) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [KpiHeader(title), ...children]),
      );

  static String _type(dynamic v) => switch (Fmt.str(v)) {
        'JournalVoucher' => 'Expense / journal',
        'SalesReturn' => 'Sales return',
        'PurchaseInvoice' => 'Purchase',
        'OpeningBalance' => 'Opening entry',
        final s => s.replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' '),
      };

  static String _stamp(dynamic v) {
    final d = Fmt.date(v);
    return d == null ? Fmt.str(v) : DateFormat('dd MMM, hh:mm a').format(d);
  }

  Widget _banner(String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppTheme.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary)),
      );
}
