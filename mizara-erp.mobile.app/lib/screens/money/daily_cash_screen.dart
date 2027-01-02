import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/purchase_provider.dart';
import '../../providers/staff_provider.dart';
import '../expenses/expense_form_screen.dart';
import '../staff/staff_forms.dart';

/// Indian notes and coins (same list as Daily Cash on the web).
const List<(String, int)> _denoms = [
  ('N', 500), ('N', 200), ('N', 100), ('N', 50), ('N', 20), ('N', 10),
  ('C', 20), ('C', 10), ('C', 5), ('C', 2), ('C', 1),
];

String _key((String, int) d) => '${d.$1}${d.$2}';
String _label((String, int) d) => '₹${d.$2}${d.$1 == 'C' ? ' coin' : ''}';

Future<dynamic> _post(String endpoint, dynamic body) async {
  final res = await ApiService.post(endpoint, body: body);
  if (res.statusCode == 401) throw 'Your session ended. Please sign in again.';
  if (res.statusCode == 403) throw 'You do not have the Daily Cash screen. Ask the admin to give it in App Menu Allocation.';
  if (res.statusCode == 404) throw 'The server does not have Daily Cash for the app yet.';
  if (res.statusCode != 200) {
    try {
      final j = jsonDecode(res.body);
      if (j is Map && j['message'] != null) throw j['message'].toString();
    } on FormatException catch (_) {}
    throw 'Server error (${res.statusCode})';
  }
  return jsonDecode(res.body);
}

Map<String, int> _readNotes(dynamic json) {
  final m = <String, int>{};
  if (json == null || Fmt.str(json).isEmpty) return m;
  try {
    for (final e in (jsonDecode(Fmt.str(json)) as List)) {
      final c = Fmt.toInt(e['c']);
      if (c > 0) m['${e['t']}${Fmt.toDouble(e['d']).round()}'] = c;
    }
  } catch (_) {}
  return m;
}

String _notesJson(Map<String, int> m) => jsonEncode(_denoms
    .where((d) => (m[_key(d)] ?? 0) > 0)
    .map((d) => {'t': d.$1, 'd': d.$2, 'c': m[_key(d)]})
    .toList());

double _sum(Map<String, int> m) => _denoms.fold(0.0, (s, d) => s + (m[_key(d)] ?? 0) * d.$2);

String _day(dynamic v) => Fmt.str(v).length >= 10 ? Fmt.str(v).substring(0, 10) : Fmt.str(v);

/// Until 6 in the morning the evening's day is still being closed.
bool isCashNight(DateTime now) => now.hour < 6;

/// The day Daily Cash starts on, and the last earlier day still open ('' = none). Same rule as the web page:
/// after midnight it is yesterday while that is open and today has not been opened; otherwise today.
(String day, String pending) chooseCashDay(DateTime now, List<Map<String, dynamic>> rows) {
  final today = Fmt.apiDate(now);
  final yesterday = Fmt.apiDate(DateTime(now.year, now.month, now.day - 1));
  final open = rows.where((r) => Fmt.str(r['dc_status']) == 'Open').map((r) => _day(r['dc_date'])).where((d) => d.isNotEmpty && d.compareTo(today) < 0).toList()..sort();
  final pending = open.isEmpty ? '' : open.last;
  final todayOpened = rows.any((r) => _day(r['dc_date']) == today);
  return (isCashNight(now) && !todayOpened && pending == yesterday ? yesterday : today, pending);
}

/// Money in hand at the end of a day: every cash pot + bank account, not the owner's money. start + sales − expenses + other = total.
typedef HandTotal = ({double start, double sales, double expenses, double other, double cash, double bank, double total});

/// From getMoneyBook for one day; null before the money book starts. Same rule as the web page (handTotal).
HandTotal? handTotal(String day, List pots, List rows) {
  final own = pots.where((p) => Fmt.str(p['mp_type']) != 'Owner' && _day(p['mp_opening_date']).compareTo(day) <= 0).toList();
  if (own.isEmpty) return null;
  final ids = own.map((p) => Fmt.toInt(p['mp_id'])).toSet();
  double r(double v) => (v * 100).round() / 100;
  double sum(Iterable a, double Function(dynamic) f) => r(a.fold(0.0, (s, x) => s + f(x)));
  double net(dynamic m) => Fmt.toDouble(m['mv_in']) - Fmt.toDouble(m['mv_out']);
  final mine = rows.where((m) => ids.contains(Fmt.toInt(m['mp_id']))).toList();
  final start = sum(own, (p) => Fmt.toDouble(p['mp_bf']));
  final sales = sum(mine.where((m) => Fmt.str(m['mv_source_type']) == 'DailyCash' && Fmt.toInt(m['mv_sort']) == 1), net);
  final expenses = sum(mine.where((m) => Fmt.str(m['mv_source_type']) == 'Expense'), (m) => -net(m));
  final cash = sum(own.where((p) => Fmt.str(p['mp_type']) != 'Bank'), (p) => Fmt.toDouble(p['mp_balance']));
  final bank = sum(own.where((p) => Fmt.str(p['mp_type']) == 'Bank'), (p) => Fmt.toDouble(p['mp_balance']));
  return (start: start, sales: sales, expenses: expenses, other: r(cash + bank - start - sales + expenses), cash: cash, bank: bank, total: r(cash + bank));
}

// ═══════════════════════════ List of days ═══════════════════════════

/// Daily Cash: open the day (opening count), close it on its own screen (only once opened), edit either.
class DailyCashScreen extends StatefulWidget {
  const DailyCashScreen({super.key});

  @override
  State<DailyCashScreen> createState() => _DailyCashScreenState();
}

class _DailyCashScreenState extends State<DailyCashScreen> with WidgetsBindingObserver {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _shops = [];
  int _shop = 0;
  List<Map<String, dynamic>> _rows = [];
  // The day's money in / out entered from here
  List<Map<String, dynamic>> _expenses = [];
  List<AdvanceEntry> _advances = [];
  List<StaffPurchaseEntry> _purchases = [];
  String _staffNote = '';
  int? _collection; // the shop's daily collection account
  List<Map<String, dynamic>> _bankAcc = [];   // bank accounts of the shop (details, book balance)
  List<Map<String, dynamic>> _dayBanks = [];  // the day's opening / closing per account
  List<Map<String, dynamic>> _moves = [];     // the rest of the day from the money book (salary, purchases, transfers…)

  /// The day shown (yyyy-MM-dd): open / close day and new entries go to it.
  String _date = Fmt.apiDate(DateTime.now());
  String _pending = '';     // last earlier day still open
  bool _chosen = false;     // picked by the user: kept until the morning
  String _clock = '';
  Map<String, dynamic>? _oldRow; // the day shown when it is older than the recent days
  final _scroll = ScrollController();

  HandTotal? _hand;          // cash + bank at the end of the day shown
  bool _handSteps = false;   // the day's sums are known (needs the Money Book screen)

  String get _today => Fmt.apiDate(DateTime.now());
  bool get _isToday => _date == _today;
  DateTime get _dateValue => DateTime.parse(_date);
  String get _word => _isToday ? 'today' : 'on ${Fmt.day(_date)}';
  Map<String, dynamic>? get _dayRow {
    for (final r in [..._rows, ?_oldRow]) {
      if (_day(r['dc_date']) == _date) return r;
    }
    return null;
  }

  String _clockState() {
    final n = DateTime.now();
    return '${Fmt.apiDate(n)}${isCashNight(n)}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  /// The app was left open over midnight or until the morning: look again which day to show.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _clock.isNotEmpty && _clock != _clockState()) _load();
  }

  void _clearDay() {
    _expenses = []; _advances = []; _purchases = []; _dayBanks = []; _moves = []; _oldRow = null; _hand = null;
  }

  /// Show another day (arrows, calendar, recent days).
  void _goTo(String date) {
    if (date.compareTo(_today) > 0) return;
    setState(() { _date = date; _chosen = date != _today; _clearDay(); });
    _loadDay();
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  void _move(int days) {
    final d = _dateValue;
    _goTo(Fmt.apiDate(DateTime(d.year, d.month, d.day + days)));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _dateValue, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) _goTo(Fmt.apiDate(d));
  }

  Future<void> _init() async {
    try {
      final shops = await _post(ApiConstants.shopsEndpoint, {});
      _shops = (shops as List).map((e) => Map<String, dynamic>.from(e)).where((s) => Fmt.str(s['s_active_yn']) != 'N').toList()
        ..sort((a, b) => Fmt.str(a['s_name']).compareTo(Fmt.str(b['s_name'])));
      if (_shops.isNotEmpty) _shop = Fmt.toInt(_shops.first['s_id']);
      await _load();
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final now = DateTime.now();
      final j = await _post(ApiConstants.dailyCashListEndpoint, {
        'shop': _shop,
        'from_date': Fmt.apiDate(now.subtract(const Duration(days: 45))),
        'to_date': Fmt.apiDate(now),
      });
      _rows = (j as List).map((e) => Map<String, dynamic>.from(e)).toList()
        ..sort((a, b) => _day(b['dc_date']).compareTo(_day(a['dc_date'])));
      final clock = _clockState();
      final (day, pending) = chooseCashDay(DateTime.now(), _rows);
      _pending = pending;
      if (_clock != clock) {
        if (!isCashNight(DateTime.now())) _chosen = false;
        if (!_chosen && _date != day) { _date = day; _clearDay(); }
        _clock = clock;
      }
      if (mounted) setState(() => _loading = false);
      _loadDay();
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  /// The day's expenses, salary advances, staff purchases and other money + the collection account (each may fail on its own).
  Future<void> _loadDay() async {
    final t = _date, shop = _shop;
    // An answer for a day or shop the user has already left is dropped.
    bool here() => mounted && _date == t && _shop == shop;
    if (mounted) context.read<PurchaseProvider>().loadLookups();
    try {
      final e = await _post(ApiConstants.expenseListEndpoint,
          {'shop': _shop, 'category': 0, 'payment_mode': '', 'account': 0, 'from_date': t, 'to_date': t});
      if (!here()) return;
      _expenses = (e as List).map((x) => Map<String, dynamic>.from(x)).where((x) => Fmt.str(x['ex_payment_mode']) != 'Purchase').toList();
    } catch (_) {}
    try {
      final b = await _post(ApiConstants.bankAccountsEndpoint, _shop);
      if (!here()) return;
      _bankAcc = (b as List).map((x) => Map<String, dynamic>.from(x))
          .where((x) => Fmt.str(x['ba_active_yn']) != 'N' && (x['ba_shop'] == null || Fmt.toInt(x['ba_shop']) == _shop)).toList();
      final d = await _post(ApiConstants.dailyCashBanksEndpoint, {'id': 0, 'shop': _shop, 'date': t});
      if (!here()) return;
      _dayBanks = (d as List).map((x) => Map<String, dynamic>.from(x)).toList();
    } catch (_) {}
    try {
      final c = await _post(ApiConstants.collectionAccountEndpoint, {'shop': _shop, 'account': 0});
      if (!here()) return;
      final id = Fmt.toInt(c['id']);
      _collection = id > 0 ? id : null;
    } catch (_) {}
    if (!here()) return;
    _staffNote = '';
    try {
      final f = {'employee': 0, 'shop': _shop, 'month': t.substring(0, 7)};
      final a = await _post(ApiConstants.salaryAdvancesEndpoint, f);
      if (!here()) return;
      _advances = (a as List).map((x) => AdvanceEntry.fromJson(Map<String, dynamic>.from(x))).where((x) => Fmt.apiDate(x.date) == t).toList();
      final p = await _post(ApiConstants.staffPurchasesEndpoint, f);
      if (!here()) return;
      _purchases = (p as List).map((x) => StaffPurchaseEntry.fromJson(Map<String, dynamic>.from(x))).where((x) => Fmt.apiDate(x.date) == t).toList();
    } catch (_) {
      if (!here()) return;
      _staffNote = 'Salary advances and staff purchases are for supervisors.';
    }
    setState(() {});
    // Days older than the recent list
    if (_dayRow == null && t.compareTo(Fmt.apiDate(DateTime.now().subtract(const Duration(days: 45)))) < 0) {
      try {
        final r = await _post(ApiConstants.dailyCashListEndpoint, {'shop': shop, 'from_date': t, 'to_date': t});
        if (!here()) return;
        if ((r as List).isNotEmpty) setState(() => _oldRow = Map<String, dynamic>.from(r.first));
      } catch (_) {}
    }
    // Total in hand, and the rest of the day. Needs the Money Book screen; without it only today's balances are known.
    try {
      final m = await _post(ApiConstants.moneyBookEndpoint, {'shop': shop, 'pot': 0, 'from_date': t, 'to_date': t});
      if (!here()) return;
      setState(() {
        _hand = handTotal(t, m['pots'] as List, m['rows'] as List);
        _handSteps = true;
        // Names salaries, so only for those who may see the advances.
        _moves = _staffNote.isNotEmpty ? [] : (m['rows'] as List).map((x) => Map<String, dynamic>.from(x))
          .where((x) => Fmt.str(x['mv_source_type']) != 'Expense' && Fmt.str(x['mv_type']) != 'Salary advance').toList();
      });
    } catch (_) {
      if (!here() || !_isToday) return;
      try {
        final p = await _post(ApiConstants.moneyPotsEndpoint, {'shop': shop});
        if (!here()) return;
        setState(() { _hand = handTotal(t, p as List, const []); _handSteps = false; });
      } catch (_) {}
    }
  }

  Future<void> _saveCollection(int? id) async {
    setState(() => _collection = id);
    try {
      final r = await _post(ApiConstants.collectionAccountSaveEndpoint, {'shop': _shop, 'account': id ?? 0});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Fmt.toInt(r['id']) > 0 ? 'Daily collection account saved' : Fmt.str(r['message']))));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _afterForm(Future<dynamic> f) async {
    await f;
    _load();
  }

  Widget _entryCard(String title, IconData icon, Color color, String addLabel, VoidCallback onAdd, List<Widget> rows, double total, {String? note}) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 6),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
              TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add, size: 18), label: Text(addLabel)),
            ]),
            ...rows,
            if (rows.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(note ?? 'None $_word', style: const TextStyle(color: AppTheme.textSecondary))),
            if (rows.isNotEmpty) ...[
              const Divider(height: 12),
              Row(children: [const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.bold))), Text(Fmt.money(total), style: const TextStyle(fontWeight: FontWeight.bold))]),
            ],
          ]),
        ),
      );

  Widget _handCard(HandTotal h) {
    Widget line(String l, double v, {Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(l, style: const TextStyle(color: AppTheme.textSecondary))),
            Text(Fmt.money(v), style: TextStyle(fontWeight: FontWeight.w600, color: c)),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Total in hand ${_isToday ? 'now' : _word}', style: const TextStyle(fontWeight: FontWeight.bold)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Fmt.money(h.total), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: AppTheme.success)),
          ),
          const SizedBox(height: 4),
          line('Cash', h.cash),
          line('Bank', h.bank),
          if (_handSteps) ...[
            const Divider(height: 12),
            line('Start of day', h.start),
            line('+ Sales', h.sales, c: AppTheme.success),
            line('− Expenses', h.expenses, c: AppTheme.danger),
            line(h.other < 0 ? '− Salary, purchases & other' : '+ Other', h.other.abs()),
          ],
          if (Fmt.str(_dayRow?['dc_status']) != 'Closed' && h.sales == 0)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text("The day's sales are added when the day is closed.", style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
        ]),
      ),
    );
  }

  Widget _bankCard() {
    Map<String, dynamic>? day(int id) => _dayBanks.where((b) => Fmt.toInt(b['dcb_account']) == id).firstOrNull;
    final opening = Fmt.toDouble(day(_collection ?? 0)?['dcb_opening_balance']);
    final erpBank = Fmt.toDouble(_dayRow?['dc_erp_bank']);
    Widget fig(String l, String v, {Color? c}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          Text(v, style: TextStyle(fontWeight: FontWeight.bold, color: c)),
        ]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.account_balance_rounded, color: AppTheme.primary, size: 20),
            const SizedBox(width: 6),
            const Expanded(child: Text('Collection bank account', style: TextStyle(fontWeight: FontWeight.bold))),
            Flexible(child: Text('Opening ${Fmt.money(opening, compact: true)}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
          ..._bankAcc.where((b) => Fmt.toInt(b['ba_id']) == _collection).map((b) {
            final id = Fmt.toInt(b['ba_id']);
            final d = day(id);
            final isCol = id == _collection;
            final sub = [Fmt.str(b['ba_bank_name']), if (Fmt.str(b['ba_account_no']).isNotEmpty) 'A/c ${b['ba_account_no']}', if (Fmt.str(b['ba_ifsc']).isNotEmpty) 'IFSC ${b['ba_ifsc']}']
                .where((s) => s.isNotEmpty).join(' · ');
            return Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isCol ? AppTheme.success.withValues(alpha: 0.06) : null,
                border: Border.all(color: isCol ? AppTheme.success.withValues(alpha: 0.5) : Colors.grey.shade300),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(Fmt.str(b['ba_name']), style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
                  Text(Fmt.str(b['ba_type']), style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                  if (isCol) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.verified_rounded, size: 16, color: AppTheme.success)),
                ]),
                if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                const SizedBox(height: 6),
                Wrap(spacing: 18, runSpacing: 6, children: [
                  fig('Opening $_word', d == null ? '—' : Fmt.money(d['dcb_opening_balance'], compact: true)),
                  if (isCol && erpBank > 0) fig('Card / UPI $_word', '+${Fmt.money(erpBank, compact: true)}', c: AppTheme.success),
                  if (d != null && d['dcb_closing_balance'] != null) fig('Closing $_word', Fmt.money(d['dcb_closing_balance'], compact: true)),
                  fig(_isToday ? 'Book balance' : 'Book balance now', Fmt.money(b['ba_ledger_balance'], compact: true)),
                ]),
              ]),
            );
          }),
        ]),
      ),
    );
  }

  Widget _entryRow(String title, String sub, double amount, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
              ]),
            ),
            Text(Fmt.money(amount, compact: true), style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Future<void> _openDay(bool close, {Map<String, dynamic>? row}) async {
    final r = row ?? _dayRow;
    if (close && r == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Open the day first')));
      return;
    }
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _DayScreen(
        close: close,
        id: r == null ? 0 : Fmt.toInt(r['dc_id']),
        shop: r == null ? _shop : Fmt.toInt(r['dc_shop']),
        date: r == null ? _date : _day(r['dc_date']),
      ),
    ));
    if (saved == true) _load();
  }

  void _rowMenu(Map<String, dynamic> r) {
    final closed = Fmt.str(r['dc_status']) == 'Closed';
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(Fmt.day(r['dc_date']), style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(
            leading: const Icon(Icons.list_alt_rounded, color: AppTheme.primary),
            title: const Text('Show this day'),
            onTap: () { Navigator.pop(ctx); _goTo(_day(r['dc_date'])); },
          ),
          ListTile(
            leading: const Icon(Icons.wb_sunny_outlined, color: Colors.orange),
            title: const Text('Edit opening'),
            onTap: () { Navigator.pop(ctx); _openDay(false, row: r); },
          ),
          ListTile(
            leading: const Icon(Icons.nights_stay_outlined, color: AppTheme.success),
            title: Text(closed ? 'Edit day close' : 'Close day'),
            onTap: () { Navigator.pop(ctx); _openDay(true, row: r); },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _dayRow;
    final status = t == null ? 'Not opened' : Fmt.str(t['dc_status']);
    return Scaffold(
      appBar: AppBar(title: const Text('Daily Cash'), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))]),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(controller: _scroll, padding: const EdgeInsets.all(12), children: [
                if (_shops.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DropdownButtonFormField<int>(
                      initialValue: _shop,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Shop', isDense: true, border: OutlineInputBorder()),
                      items: _shops.map((s) => DropdownMenuItem(value: Fmt.toInt(s['s_id']), child: Text(Fmt.str(s['s_name'])))).toList(),
                      onChanged: (v) { if (v != null) { _shop = v; _rows = []; _clearDay(); if (!_chosen) _clock = ''; _load(); } },
                    ),
                  ),
                if (_pending.isNotEmpty && _pending != _date)
                  Card(
                    color: Colors.orange.shade50,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.nights_stay_outlined, color: Colors.orange.shade800),
                      title: Text('${Fmt.day(_pending)} is not closed yet', style: const TextStyle(fontWeight: FontWeight.w600)),
                      trailing: TextButton(onPressed: () => _goTo(_pending), child: const Text('Go to it')),
                    ),
                  ),
                Row(children: [
                  IconButton(onPressed: () => _move(-1), tooltip: 'Previous day', icon: const Icon(Icons.chevron_left)),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 16),
                      label: Text(Fmt.day(_date), overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  IconButton(onPressed: _isToday ? null : () => _move(1), tooltip: 'Next day', icon: const Icon(Icons.chevron_right)),
                  if (!_isToday) TextButton(onPressed: () => _goTo(_today), child: const Text('Today')),
                ]),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Text(_isToday ? 'Today' : 'This day', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 8),
                        _StatusChip(status),
                        const Spacer(),
                        Flexible(child: Text(Fmt.day(_date), style: const TextStyle(color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis)),
                      ]),
                      if (t != null) ...[
                        const SizedBox(height: 8),
                        Wrap(spacing: 16, runSpacing: 4, children: [
                          Text('Cash opening ${Fmt.money(t['dc_opening_cash'], compact: true)}'),
                          if (Fmt.toDouble(t['dc_erp_cash']) > 0) Text('Cash sales ${Fmt.money(t['dc_erp_cash'], compact: true)}'),
                          if (Fmt.toDouble(t['dc_erp_bank']) > 0) Text('Card / UPI ${Fmt.money(t['dc_erp_bank'], compact: true)}'),
                          if (Fmt.toDouble(t['dc_expenses']) > 0) Text('Cash expenses ${Fmt.money(t['dc_expenses'], compact: true)}'),
                          if (Fmt.toDouble(t['dc_savings']) > 0) Text('Savings ${Fmt.money(t['dc_savings'], compact: true)}'),
                          if (Fmt.toDouble(t['dc_bank_deposit']) > 0) Text('Bank deposit ${Fmt.money(t['dc_bank_deposit'], compact: true)}'),
                          if (t['dc_closing_cash'] != null) Text('Closing ${Fmt.money(t['dc_closing_cash'], compact: true)}'),
                          if (t['dc_cash_difference'] != null) _DiffText('Cash', Fmt.toDouble(t['dc_cash_difference'])),
                        ]),
                      ],
                      if (Fmt.str(t?['dc_remarks']).isNotEmpty)
                        Padding(padding: const EdgeInsets.only(top: 6), child: Text(Fmt.str(t!['dc_remarks']), style: const TextStyle(color: AppTheme.textSecondary))),
                      if (!_isToday)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('Close day and anything you add here go to ${Fmt.day(_date)}.',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.orange.shade800)),
                        ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: Colors.orange.shade700),
                            onPressed: _loading ? null : () => _openDay(false),
                            icon: const Icon(Icons.wb_sunny_outlined),
                            label: Text(t == null ? 'Open day' : 'Edit opening'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: AppTheme.success),
                            onPressed: _loading || t == null ? null : () => _openDay(true),
                            icon: const Icon(Icons.nights_stay_outlined),
                            label: Text(status == 'Closed' ? 'Edit close' : 'Close day'),
                          ),
                        ),
                      ]),
                      if (t == null)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Close day is available after the day is opened.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                        ),
                    ]),
                  ),
                ),
                if (_hand != null) _handCard(_hand!),
                // Daily collection account: card / UPI sales go here; Close day adds them to its closing balance.
                Builder(builder: (context) {
                  final accounts = context.watch<PurchaseProvider>().accountsFor(_shop);
                  if (accounts.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 2),
                    child: DropdownButtonFormField<int?>(
                      key: ValueKey('col-$_shop-$_collection-${accounts.length}'),
                      initialValue: accounts.any((a) => a.id == _collection) ? _collection : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Daily collection account (card / UPI received here)', isDense: true, border: OutlineInputBorder()),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('Not set')),
                        ...accounts.map((a) => DropdownMenuItem<int?>(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis))),
                      ],
                      onChanged: _saveCollection,
                    ),
                  );
                }),
                if (_bankAcc.any((b) => Fmt.toInt(b['ba_id']) == _collection)) _bankCard(),
                const SizedBox(height: 6),
                _entryCard(
                  'Expenses $_word', Icons.receipt_long_rounded, AppTheme.danger, 'Add',
                  () => _afterForm(Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExpenseFormScreen(date: _dateValue)))),
                  _expenses.map((e) => _entryRow(
                        Fmt.str(e['ex_category_name']).isEmpty ? Fmt.str(e['ex_description']) : Fmt.str(e['ex_category_name']),
                        [Fmt.str(e['ex_description']), Fmt.str(e['ex_paid_to'])].where((s) => s.isNotEmpty).join(' · '),
                        Fmt.toDouble(e['ex_amount']),
                        () => _afterForm(Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExpenseFormScreen(expenseId: Fmt.toInt(e['ex_id']))))),
                      )).toList(),
                  _expenses.fold(0.0, (s, e) => s + Fmt.toDouble(e['ex_amount'])),
                ),
                _entryCard(
                  'Salary advances $_word', Icons.person_rounded, AppTheme.primary, 'Add',
                  () => _afterForm(AdvanceFormScreen.open(context, date: _dateValue)),
                  _advances.map((a) => _entryRow(a.employeeName, a.mode == 'Bank' ? (a.accountName.isEmpty ? 'Bank' : a.accountName) : (a.potName.isEmpty ? 'Cash' : a.potName),
                      a.amount, () => _afterForm(AdvanceFormScreen.open(context, entry: a)))).toList(),
                  _advances.fold(0.0, (s, a) => s + a.amount),
                  note: _staffNote.isEmpty ? null : _staffNote,
                ),
                _entryCard(
                  'Staff purchases $_word', Icons.shopping_bag_rounded, AppTheme.success, 'Add',
                  () => _afterForm(StaffPurchaseFormScreen.open(context, date: _dateValue)),
                  _purchases.map((p) => _entryRow(p.employeeName, p.billNo.isEmpty ? p.remarks : 'Bill ${p.billNo}',
                      p.amount, () => _afterForm(StaffPurchaseFormScreen.open(context, entry: p)))).toList(),
                  _purchases.fold(0.0, (s, p) => s + p.amount),
                  note: _staffNote.isEmpty ? null : _staffNote,
                ),
                if (_moves.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          const Icon(Icons.swap_horiz_rounded, color: AppTheme.primary, size: 20),
                          const SizedBox(width: 6),
                          Expanded(child: Text('Other money in and out $_word', style: const TextStyle(fontWeight: FontWeight.bold))),
                        ]),
                        ..._moves.map((m) {
                          final v = Fmt.toDouble(m['mv_in']) - Fmt.toDouble(m['mv_out']);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(Fmt.str(m['mv_type']), style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text('${Fmt.str(m['mp_name'])} · ${Fmt.str(m['mv_description'])}', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                                ]),
                              ),
                              const SizedBox(width: 8),
                              Text('${v < 0 ? '−' : '+'}${Fmt.money(v.abs(), compact: true)}',
                                  style: TextStyle(fontWeight: FontWeight.w600, color: v < 0 ? AppTheme.danger : AppTheme.success)),
                            ]),
                          );
                        }),
                      ]),
                    ),
                  ),
                const SizedBox(height: 8),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text('RECENT DAYS', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                ),
                if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                if (!_loading && _rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No days recorded yet'))),
                if (!_loading)
                  ..._rows.map((r) => Card(
                        child: ListTile(
                          onTap: () => _rowMenu(r),
                          title: Row(children: [
                            Expanded(child: Text(Fmt.day(r['dc_date']), style: const TextStyle(fontWeight: FontWeight.w600))),
                            _StatusChip(Fmt.str(r['dc_status'])),
                          ]),
                          subtitle: Wrap(spacing: 12, runSpacing: 2, children: [
                            Text('Open ${Fmt.money(r['dc_opening_cash'], compact: true)}'),
                            if (r['dc_closing_cash'] != null) Text('Close ${Fmt.money(r['dc_closing_cash'], compact: true)}'),
                            if (Fmt.toDouble(r['dc_savings']) > 0) Text('Savings ${Fmt.money(r['dc_savings'], compact: true)}'),
                            if (r['dc_cash_difference'] != null) _DiffText('Diff', Fmt.toDouble(r['dc_cash_difference'])),
                          ]),
                          trailing: const Icon(Icons.chevron_right),
                        ),
                      )),
              ]),
            ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip(this.status);
  @override
  Widget build(BuildContext context) {
    final c = status == 'Closed' ? AppTheme.success : status == 'Open' ? Colors.orange.shade800 : AppTheme.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
      child: Text(status, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.bold)),
    );
  }
}

class _DiffText extends StatelessWidget {
  final String label;
  final double v;
  const _DiffText(this.label, this.v);
  @override
  Widget build(BuildContext context) {
    final c = v < 0 ? AppTheme.danger : v > 0 ? Colors.orange.shade800 : AppTheme.success;
    final word = v < 0 ? 'short' : v > 0 ? 'excess' : 'tallied';
    return Text('$label ${v == 0 ? '' : Fmt.money(v.abs(), compact: true)} $word', style: TextStyle(color: c, fontWeight: FontWeight.w600));
  }
}

// ═══════════════════════════ Open / close one day ═══════════════════════════

class _DayScreen extends StatefulWidget {
  final bool close;
  final int id, shop;
  final String date;
  const _DayScreen({required this.close, required this.id, required this.shop, required this.date});

  @override
  State<_DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends State<_DayScreen> {
  bool _loading = true, _saving = false;
  String? _error;
  Map<String, dynamic> _dc = {};
  List<Map<String, dynamic>> _banks = [];
  int _v = 0; // bumps to rebuild note fields after "Copy opening" / "Pick savings"

  Map<String, int> _open = {}, _close = {}, _sav = {}, _dep = {};
  bool _closeEntered = false;

  final _erpCash = TextEditingController(), _erpBank = TextEditingController(), _deposit = TextEditingController();
  final _savings = TextEditingController(), _remarks = TextEditingController();
  final Map<int, TextEditingController> _bankOpen = {}, _bankClose = {};
  int? _collectionAccount, _depositAccount, _savingsAccount;
  String _savingsSource = 'Cash';
  /// Bank accounts whose closing follows opening + what they received today, until typed over.
  final Set<int> _autoBank = {};

  double _expectedFor(int id) {
    var v = _val(_bankOpen[id]!);
    if (id == _collectionAccount) v += _val(_erpBank) - _savingsFromBank;
    if (id == _depositAccount) v += _val(_deposit);
    if (id == _savingsAccount) v += _savingsAmt;
    return (v * 100).round() / 100;
  }

  void _refreshAuto() {
    for (final id in _autoBank) {
      final v = _expectedFor(id);
      final t = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
      if (_bankClose[id]!.text != t) _bankClose[id]!.text = t;
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(() {
      fn();
      if (_autoBank.isNotEmpty) _refreshAuto();
    });
  }

  bool get _isClose => widget.close;
  String get _stage => Fmt.toInt(_dc['dc_id']) == 0 ? 'new' : (Fmt.str(_dc['dc_status']) == 'Closed' ? 'closed' : 'open');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_erpCash, _erpBank, _deposit, _savings, _remarks, ..._bankOpen.values, ..._bankClose.values]) {
      c.dispose();
    }
    super.dispose();
  }

  String _num(dynamic v) {
    if (v == null) return '';
    final d = Fmt.toDouble(v);
    if (d == 0) return '';
    return d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toStringAsFixed(2);
  }

  double _val(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  Future<void> _load() async {
    try {
      final key = {'id': widget.id, 'shop': widget.shop, 'date': widget.date};
      final results = await Future.wait([_post(ApiConstants.dailyCashGetEndpoint, key), _post(ApiConstants.dailyCashBanksEndpoint, key)]);
      _dc = Map<String, dynamic>.from(results[0] as Map);
      _banks = (results[1] as List).map((e) => Map<String, dynamic>.from(e)).toList();
      _open = _readNotes(_dc['dc_opening_denoms']);
      _sav = _readNotes(_dc['dc_savings_denoms']);
      _dep = _readNotes(_dc['dc_deposit_denoms']);
      _closeEntered = _dc['dc_closing_denoms'] != null;
      // Closing is saved as what stayed in the cash box; the drawer count adds back the notes moved out.
      final stays = _readNotes(_dc['dc_closing_denoms']);
      _close = {for (final d in _denoms) _key(d): (stays[_key(d)] ?? 0) + (_sav[_key(d)] ?? 0) + (_dep[_key(d)] ?? 0)}
        ..removeWhere((k, v) => v == 0);
      _erpCash.text = _num(_dc['dc_erp_cash']);
      _erpBank.text = _num(_dc['dc_erp_bank']);
      _deposit.text = _num(_dc['dc_bank_deposit']);
      _savings.text = _num(_dc['dc_savings']);
      _remarks.text = Fmt.str(_dc['dc_remarks']);
      _collectionAccount = _dc['dc_collection_account'] == null ? null : Fmt.toInt(_dc['dc_collection_account']);
      _depositAccount = _dc['dc_deposit_account'] == null ? null : Fmt.toInt(_dc['dc_deposit_account']);
      _savingsAccount = _dc['dc_savings_account'] == null ? null : Fmt.toInt(_dc['dc_savings_account']);
      _savingsSource = Fmt.str(_dc['dc_savings_source']).isEmpty ? 'Cash' : Fmt.str(_dc['dc_savings_source']);
      for (final b in _banks) {
        final id = Fmt.toInt(b['dcb_account']);
        _bankOpen[id] = TextEditingController(text: _num(b['dcb_opening_balance']));
        _bankClose[id] = TextEditingController(text: b['dcb_closing_balance'] == null ? '' : Fmt.toDouble(b['dcb_closing_balance']).toString().replaceAll(RegExp(r'\.0$'), ''));
      }
      if (_isClose && Fmt.str(_dc['dc_status']) != 'Closed') {
        _autoBank.addAll(_banks.where((b) => b['dcb_closing_balance'] == null).map((b) => Fmt.toInt(b['dcb_account'])));
        if (_collectionAccount == null) {
          try {
            final c = await _post(ApiConstants.collectionAccountEndpoint, {'shop': widget.shop, 'account': 0});
            final id = Fmt.toInt(c['id']);
            if (_banks.any((b) => Fmt.toInt(b['dcb_account']) == id)) _collectionAccount = id;
          } catch (_) {}
        }
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  // ─── Live figures (mirror createOrUpdateDailyCash / the web page) ───
  double get _openingCash => _sum(_open);
  double get _countedCash => _sum(_close);
  int _stays((String, int) d) => (_close[_key(d)] ?? 0) - (_sav[_key(d)] ?? 0) - (_dep[_key(d)] ?? 0);
  double? get _closingCash => _closeEntered ? _denoms.fold<double>(0.0, (s, d) => s + _stays(d) * d.$2) : null;
  double get _savingsNotes => _sum(_sav);
  double get _depositNotes => _sum(_dep);
  bool get _canMoveSavings => _savingsSource == 'Cash';
  double get _savingsAmt => _val(_savings);
  double get _savingsFromCash => _savingsSource == 'Cash' ? _savingsAmt : 0;
  double get _savingsFromBank => _savingsSource == 'Bank' ? _savingsAmt : 0;
  double get _savingsToBank => _banks.any((b) => Fmt.toInt(b['dcb_account']) == _savingsAccount) ? _savingsAmt : 0;
  double get _expectedCash => _openingCash + _val(_erpCash) - Fmt.toDouble(_dc['dc_expenses']) - _val(_deposit) - _savingsFromCash
      - Fmt.toDouble(_dc['dc_purchase_cash']) + Fmt.toDouble(_dc['dc_other_cash']);
  double? get _cashDiff => _closingCash == null ? null : ((_closingCash! - _expectedCash) * 100).round() / 100;
  double get _bankOpening => _bankOpen.values.fold(0.0, (s, c) => s + _val(c));
  double? get _bankClosing => _banks.isEmpty || _bankClose.values.any((c) => c.text.trim().isEmpty) ? null : _bankClose.values.fold<double>(0.0, (s, c) => s + _val(c));
  double get _expectedBank => _bankOpening + _val(_erpBank) + _val(_deposit) - Fmt.toDouble(_dc['dc_bank_expenses'])
      + (_savingsToBank - _savingsFromBank) - Fmt.toDouble(_dc['dc_purchase_bank']) + Fmt.toDouble(_dc['dc_other_bank']);
  double? get _bankDiff => _bankClosing == null ? null : ((_bankClosing! - _expectedBank) * 100).round() / 100;
  double? get _bookCash => _dc['dc_opening_difference'] == null ? null : _openingCash - Fmt.toDouble(_dc['dc_opening_difference']);

  void _syncMoves() {
    if (_canMoveSavings && _savingsNotes > 0) _savings.text = _num(_savingsNotes);
    if (_depositNotes > 0) _deposit.text = _num(_depositNotes);
  }

  void _pickSavings() {
    var left = _savingsAmt;
    final next = <String, int>{};
    for (final d in _denoms) {
      final free = (_close[_key(d)] ?? 0) - (_dep[_key(d)] ?? 0);
      final n = (left / d.$2 + 1e-9).floor().clamp(0, free < 0 ? 0 : free);
      if (n > 0) next[_key(d)] = n;
      left = ((left - n * d.$2) * 100).round() / 100;
    }
    setState(() { _sav = next; _v++; _syncMoves(); });
    if (left > 0) _toast('Not enough notes for the savings — ${Fmt.money(left)} short');
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save(bool closeDay, {bool reopen = false}) async {
    if (reopen) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reopen this day?'),
          content: const Text('The day goes back to open; close it again after your changes.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reopen')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    if (!_canMoveSavings) _sav = {};
    if ((_savingsNotes > 0 || _depositNotes > 0) && !_closeEntered) return _toast('Count the closing cash before moving notes');
    for (final d in _denoms) {
      if (_stays(d) < 0) return _toast('More ${_label(d)} moved than counted in the drawer');
    }
    _syncMoves();
    if (_val(_deposit) > 0 && _depositAccount == null) return _toast('Select the account the cash was deposited to');
    if (_val(_erpBank) > 0 && _banks.isNotEmpty && _collectionAccount == null) return _toast('Select the account the card / UPI collections were received in');
    if (_savingsAmt > 0 && _savingsSource == 'Bank' && _collectionAccount == null) return _toast('Savings from bank are taken from the collection account — select it first');
    if (closeDay && !_closeEntered) return _toast('Enter the closing cash count before closing the day');
    if (closeDay && _bankClose.values.any((c) => c.text.trim().isEmpty)) return _toast('Enter the closing balance of every bank account');

    final wasClosed = _stage == 'closed';
    if (closeDay && !wasClosed && ((_cashDiff ?? 0) != 0 || (_bankDiff ?? 0) != 0)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Close the day with a difference?'),
          content: Text('Cash difference: ${Fmt.money(_cashDiff ?? 0)}\nBank difference: ${Fmt.money(_bankDiff ?? 0)}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close Day')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    final stays = {for (final d in _denoms) _key(d): _stays(d)}..removeWhere((k, v) => v <= 0);
    setState(() => _saving = true);
    try {
      final r = await _post(ApiConstants.dailyCashSaveEndpoint, {
        'dc_id': Fmt.toInt(_dc['dc_id']),
        'dc_shop': widget.shop,
        'dc_date': widget.date,
        'dc_opening_denoms': _notesJson(_open),
        'dc_closing_denoms': _closeEntered ? _notesJson(stays) : null,
        'dc_erp_cash': _val(_erpCash),
        'dc_erp_bank': _val(_erpBank),
        'dc_collection_account': _collectionAccount,
        'dc_bank_deposit': _val(_deposit),
        'dc_deposit_account': _val(_deposit) > 0 ? _depositAccount : null,
        'dc_savings': _savingsAmt,
        'dc_savings_source': _savingsSource,
        'dc_savings_account': _savingsAccount,
        'dc_remarks': _remarks.text.trim(),
        'dc_savings_denoms': _notesJson(_sav),
        'dc_deposit_denoms': _notesJson(_dep),
        'dc_banks': _banks.map((b) {
          final id = Fmt.toInt(b['dcb_account']);
          final c = _bankClose[id]!.text.trim();
          return {'dcb_account': id, 'dcb_opening_balance': _val(_bankOpen[id]!), 'dcb_closing_balance': c.isEmpty ? null : double.tryParse(c)};
        }).toList(),
        'dc_close_day': closeDay ? 'Y' : 'N',
        'dc_upd_by': user?.id ?? 0,
      });
      final msg = Fmt.str(r['message']);
      if (!mounted) return;
      setState(() => _saving = false);
      if (msg == 'Success') {
        _toast(reopen ? 'Day reopened' : closeDay ? (wasClosed ? 'Saved' : 'Day closed') : (_stage == 'new' ? 'Day opened' : 'Saved'));
        Navigator.of(context).pop(true);
      } else {
        _toast(msg.isEmpty ? 'Could not save' : msg);
        if (msg.startsWith('Success')) Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) { setState(() => _saving = false); _toast(e.toString()); }
    }
  }

  // ─── Widgets ───

  Widget _card(String title, IconData icon, List<Widget> children, {Widget? action}) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, size: 18, color: AppTheme.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
              ?action,
            ]),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _countField(String tag, Map<String, int> m, (String, int) d, {VoidCallback? onChanged, bool readOnly = false}) => SizedBox(
        width: 64,
        child: TextFormField(
          key: ValueKey('$tag-${_key(d)}-$_v'),
          initialValue: (m[_key(d)] ?? 0) > 0 ? '${m[_key(d)]}' : '',
          readOnly: readOnly,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.right,
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
          onChanged: (v) {
            final c = int.tryParse(v.trim()) ?? 0;
            setState(() {
              c > 0 ? m[_key(d)] = c : m.remove(_key(d));
              onChanged?.call();
            });
          },
        ),
      );

  Widget _noteList(String tag, Map<String, int> m, {VoidCallback? onChanged, bool readOnly = false}) => Column(
        children: _denoms
            .map((d) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    SizedBox(
                      width: 80,
                      child: Text(_label(d), style: TextStyle(fontWeight: FontWeight.w600, color: d.$1 == 'C' ? Colors.orange.shade800 : AppTheme.success)),
                    ),
                    const Text('×  ', style: TextStyle(color: AppTheme.textSecondary)),
                    _countField(tag, m, d, onChanged: onChanged, readOnly: readOnly),
                    Expanded(
                      child: Text(Fmt.money((m[_key(d)] ?? 0) * d.$2, compact: true),
                          textAlign: TextAlign.right, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.textSecondary)),
                    ),
                  ]),
                ))
            .toList(),
      );

  Widget _moneyField(TextEditingController c, String label, {bool readOnly = false, String? helper, VoidCallback? onTyped}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          readOnly: readOnly,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(labelText: label, prefixText: '₹ ', isDense: true, border: const OutlineInputBorder(), helperText: helper),
          onChanged: (_) => setState(() => onTyped?.call()),
        ),
      );

  Widget _accountPick(String label, int? value, ValueChanged<int?> onChanged, {String? noneLabel}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DropdownButtonFormField<int?>(
          key: ValueKey('$label-$value'),
          initialValue: _banks.any((b) => Fmt.toInt(b['dcb_account']) == value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(noneLabel ?? 'Select account…')),
            ..._banks.map((b) => DropdownMenuItem<int?>(value: Fmt.toInt(b['dcb_account']), child: Text(Fmt.str(b['dcb_account_name']), overflow: TextOverflow.ellipsis))),
          ],
          onChanged: (v) => setState(() => onChanged(v)),
        ),
      );

  Widget _line(String label, double v, {String sign = '', bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text('$sign $label'.trim(), style: TextStyle(fontWeight: bold ? FontWeight.bold : null))),
          Text(Fmt.money(v), style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.w500, color: color)),
        ]),
      );

  Widget _diffBox(String what, double? v, String waiting) {
    final c = v == null ? AppTheme.textSecondary : v < 0 ? AppTheme.danger : v > 0 ? Colors.orange.shade800 : AppTheme.success;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
      child: Row(children: [
        Expanded(child: Text(v == null ? waiting : '$what ${v < 0 ? 'short' : v > 0 ? 'excess' : 'tallied'}', style: TextStyle(color: c, fontWeight: FontWeight.bold))),
        if (v != null) Text(Fmt.money(v), style: TextStyle(color: c, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  List<Widget> _openingCards() => [
        _card('Opening cash count', Icons.wb_sunny_outlined, [
          if (_stage == 'new')
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('Prefilled from the last closing — check each note.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
          _noteList('open', _open, readOnly: _isClose),
          const Divider(),
          _line('Opening cash', _openingCash, bold: true),
          if (_bookCash != null) ...[
            _line('Money book cash box', _bookCash!),
            if ((_openingCash - _bookCash!).abs() >= 0.01)
              _line(_openingCash > _bookCash! ? 'Opening excess' : 'Opening short', (_openingCash - _bookCash!).abs(),
                  color: _openingCash > _bookCash! ? Colors.orange.shade800 : AppTheme.danger),
          ],
        ]),
        if (_banks.isNotEmpty)
          _card('Bank opening balances', Icons.account_balance_outlined, [
            ..._banks.map((b) => _moneyField(_bankOpen[Fmt.toInt(b['dcb_account'])]!, Fmt.str(b['dcb_account_name']))),
            _line('Total', _bankOpening, bold: true),
          ]),
      ];

  List<Widget> _closingCards() {
    final moveRows = _denoms.where((d) => (_close[_key(d)] ?? 0) > 0 || (_sav[_key(d)] ?? 0) > 0 || (_dep[_key(d)] ?? 0) > 0).toList();
    return [
      _card('Closing count (all cash in the drawer)', Icons.nights_stay_outlined, [
        _noteList('close', _close, onChanged: () => _closeEntered = true),
        const Divider(),
        _line('Counted in the drawer', _countedCash, bold: true),
      ],
          action: TextButton(
            onPressed: () => setState(() { _close = Map.of(_open); _closeEntered = true; _v++; }),
            child: const Text('Copy opening'),
          )),
      _card('Collections', Icons.point_of_sale_outlined, [
        _moneyField(_erpCash, 'ERP cash sales'),
        _moneyField(_erpBank, 'ERP card / UPI / bank'),
        if (_banks.isNotEmpty && _val(_erpBank) > 0) _accountPick('Received in', _collectionAccount, (v) => _collectionAccount = v),
        Wrap(spacing: 16, runSpacing: 4, children: [
          Text('Cash expenses ${Fmt.money(_dc['dc_expenses'], compact: true)}'),
          Text('Bank expenses ${Fmt.money(_dc['dc_bank_expenses'], compact: true)}'),
          if (Fmt.toDouble(_dc['dc_purchase_cash']) != 0) Text('Purchase cash ${Fmt.money(_dc['dc_purchase_cash'], compact: true)}'),
          if (Fmt.toDouble(_dc['dc_purchase_bank']) != 0) Text('Purchase bank ${Fmt.money(_dc['dc_purchase_bank'], compact: true)}'),
          if (Fmt.toDouble(_dc['dc_other_cash']) != 0) Text('Salary & other ${Fmt.money(_dc['dc_other_cash'], compact: true)}'),
        ]),
      ]),
      _card('Savings & bank deposit', Icons.savings_outlined, [
        _moneyField(_savings, 'Savings amount', readOnly: _canMoveSavings && _savingsNotes > 0,
            helper: _canMoveSavings && _savingsNotes > 0 ? 'From the notes moved to savings' : null),
        DropdownButtonFormField<String>(
          initialValue: _savingsSource,
          decoration: const InputDecoration(labelText: 'Taken from', isDense: true, border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'Cash', child: Text('Cash drawer')),
            DropdownMenuItem(value: 'Bank', child: Text('Collection account')),
          ],
          onChanged: (v) => setState(() => _savingsSource = v ?? 'Cash'),
        ),
        const SizedBox(height: 8),
        _accountPick('Kept in', _savingsAccount, (v) => _savingsAccount = v, noneLabel: 'Savings box'),
        _moneyField(_deposit, 'Cash deposited to bank', readOnly: _depositNotes > 0,
            helper: _depositNotes > 0 ? 'From the notes moved to the bank' : null),
        if (_val(_deposit) > 0 && _banks.isNotEmpty) _accountPick('Deposited to', _depositAccount, (v) => _depositAccount = v),
      ]),
      if (_closeEntered)
        _card('Move notes at close', Icons.swap_horiz_rounded, [
          const Text('How many of each note go to savings / the bank. The rest stays in the cash box.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          const SizedBox(height: 6),
          Row(children: [
            const SizedBox(width: 80, child: Text('Note', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            const Expanded(child: Text('Drawer', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            if (_canMoveSavings) const SizedBox(width: 70, child: Text('Savings', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            if (_banks.isNotEmpty) const SizedBox(width: 70, child: Text('Bank', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            const Expanded(child: Text('Stays', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          ]),
          ...moveRows.map((d) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  SizedBox(width: 80, child: Text(_label(d), style: TextStyle(fontWeight: FontWeight.w600, color: d.$1 == 'C' ? Colors.orange.shade800 : AppTheme.success))),
                  Expanded(child: Text('${_close[_key(d)] ?? 0}', textAlign: TextAlign.center)),
                  if (_canMoveSavings) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: _countField('sav', _sav, d, onChanged: _syncMoves)),
                  if (_banks.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: _countField('dep', _dep, d, onChanged: _syncMoves)),
                  Expanded(
                    child: Text('${_stays(d)}', textAlign: TextAlign.right,
                        style: TextStyle(fontWeight: FontWeight.bold, color: _stays(d) < 0 ? AppTheme.danger : null)),
                  ),
                ]),
              )),
          const Divider(),
          if (_canMoveSavings) _line('To savings', _savingsNotes),
          if (_banks.isNotEmpty) _line('To bank', _depositNotes),
          _line('Stays in the cash box', _closingCash ?? 0, bold: true),
        ],
            action: _canMoveSavings && _savingsAmt > 0 ? TextButton(onPressed: _pickSavings, child: const Text('Pick savings')) : null),
      if (_banks.isNotEmpty)
        _card('Bank closing balances', Icons.account_balance_outlined, [
          ..._banks.map((b) {
            final id = Fmt.toInt(b['dcb_account']);
            return _moneyField(_bankClose[id]!, '${Fmt.str(b['dcb_account_name'])}  (opening ${Fmt.money(_val(_bankOpen[id]!), compact: true)})',
                helper: _autoBank.contains(id) ? 'Filled in: opening + received today — type the real balance to change it' : null,
                onTyped: () => _autoBank.remove(id));
          }),
        ]),
      _card('Reconciliation', Icons.balance_outlined, [
        const Text('Cash', style: TextStyle(fontWeight: FontWeight.bold)),
        _line('Opening', _openingCash),
        _line('ERP cash sales', _val(_erpCash), sign: '+'),
        _line('Cash expenses', Fmt.toDouble(_dc['dc_expenses']), sign: '−'),
        _line('Deposited', _val(_deposit), sign: '−'),
        _line('Savings', _savingsFromCash, sign: '−'),
        if (Fmt.toDouble(_dc['dc_purchase_cash']) != 0) _line('Purchase money', Fmt.toDouble(_dc['dc_purchase_cash']), sign: '−'),
        if (Fmt.toDouble(_dc['dc_other_cash']) != 0) _line('Salary, transfers & other', Fmt.toDouble(_dc['dc_other_cash']), sign: '+'),
        _line('Expected', _expectedCash, bold: true),
        _line('Closing (stays)', _closingCash ?? 0),
        _diffBox('Cash', _cashDiff, 'Awaiting closing count'),
        if (_banks.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('Bank', style: TextStyle(fontWeight: FontWeight.bold)),
          _line('Expected', _expectedBank, bold: true),
          _line('Closing', _bankClosing ?? 0),
          _diffBox('Bank', _bankDiff, 'Awaiting closing balances'),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _remarks,
          maxLength: 500,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Remarks', hintText: 'Reason for any difference', isDense: true, border: OutlineInputBorder()),
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = _isClose ? (_stage == 'closed' ? 'Edit day close' : 'Close day') : (_stage == 'new' ? 'Open day' : 'Edit opening');
    return Scaffold(
      appBar: AppBar(title: Text('$title · ${Fmt.day(widget.date)}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : _isClose && _stage == 'new'
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('This day is not opened yet.\nOpen the day first, then close it.', textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
                      ),
                    )
                  : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 100), children: _isClose ? _closingCards() : _openingCards()),
      bottomNavigationBar: _loading || _error != null || (_isClose && _stage == 'new')
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Row(children: [
                  if (_isClose && _stage == 'closed') ...[
                    Expanded(child: OutlinedButton(onPressed: _saving ? null : () => _save(false, reopen: true), child: const Text('Reopen'))),
                    const SizedBox(width: 10),
                  ],
                  if (_isClose && _stage == 'open') ...[
                    Expanded(child: OutlinedButton(onPressed: _saving ? null : () => _save(false), child: const Text('Save, close later'))),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: _isClose ? AppTheme.success : Colors.orange.shade700),
                      onPressed: _saving ? null : () => _save(_isClose || _stage == 'closed'),
                      icon: _saving
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Icon(_isClose ? Icons.lock_outline : Icons.wb_sunny_outlined),
                      label: Text(_isClose ? (_stage == 'closed' ? 'Save changes' : 'Close day') : (_stage == 'new' ? 'Open day' : 'Save')),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }
}
