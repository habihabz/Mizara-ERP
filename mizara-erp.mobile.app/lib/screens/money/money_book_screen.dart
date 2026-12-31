import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

/// Indian notes and coins for counting money (same list as Daily Cash on the web).
const List<(String, int)> _denoms = [
  ('N', 500), ('N', 200), ('N', 100), ('N', 50), ('N', 20), ('N', 10),
  ('C', 20), ('C', 10), ('C', 5), ('C', 2), ('C', 1),
];

/// Entry kinds of the money book. The owner's pot is filled in by the server.
class _Kind {
  final String kind, label, hint;
  final IconData icon;
  final bool from, to;
  const _Kind(this.kind, this.label, this.icon, this.from, this.to, this.hint);
}

const _kinds = [
  _Kind('Transfer', 'Transfer', Icons.swap_horiz_rounded, true, true, 'Move money between pots, e.g. cash box → change'),
  _Kind('Own money in', 'My money in', Icons.person_add_alt_rounded, false, true, 'You put your own money into a pot — the shop owes you'),
  _Kind('Own money spent', 'Paid with my money', Icons.person_rounded, false, false, 'You paid a purchase or bill yourself — the shop owes you'),
  _Kind('Repay owner', 'Pay me back', Icons.reply_rounded, true, false, 'The shop pays your money back from a pot'),
  _Kind('Money in', 'Money in', Icons.south_rounded, false, true, 'Other money received into a pot'),
  _Kind('Money out', 'Money out', Icons.north_rounded, true, false, 'Other money paid out of a pot'),
  _Kind('Excess', 'Excess', Icons.add_circle_outline, false, true, 'Counted more than the book in a pot'),
  _Kind('Shortage', 'Shortage', Icons.remove_circle_outline, true, false, 'Counted less than the book in a pot'),
];

IconData _potIcon(String type) => switch (type) {
      'Cash' => Icons.payments_rounded,
      'Change' => Icons.toll_rounded,
      'Petty' => Icons.shopping_basket_rounded,
      'Savings' => Icons.lock_rounded,
      'Bank' => Icons.account_balance_rounded,
      'Owner' => Icons.person_rounded,
      _ => Icons.wallet_rounded,
    };

Color _potColor(String type) => switch (type) {
      'Cash' => AppTheme.success,
      'Change' => const Color(0xFF0891B2),
      'Petty' => AppTheme.warning,
      'Savings' => const Color(0xFF7C3AED),
      'Bank' => const Color(0xFF1E3A8A),
      'Owner' => const Color(0xFFB45309),
      _ => AppTheme.textSecondary,
    };

/// Money book: balances of the cash box, change, petty cash, savings, banks and the owner's money,
/// this month's movements, new transfers / own-money entries and the month-end journal for the offline ERP.
class MoneyBookScreen extends StatefulWidget {
  const MoneyBookScreen({super.key});

  @override
  State<MoneyBookScreen> createState() => _MoneyBookScreenState();
}

class _MoneyBookScreenState extends State<MoneyBookScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _shops = [];
  int _shop = 0;
  int _pot = 0;
  bool _lastMonth = false;
  List<Map<String, dynamic>> _pots = [];
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<dynamic> _post(String endpoint, dynamic body) async {
    final res = await ApiService.post(endpoint, body: body);
    if (res.statusCode == 401) throw 'Your session ended. Please sign in again.';
    if (res.statusCode == 403) throw 'You do not have the Money Book screen. Ask the admin to give it in App Menu Allocation.';
    if (res.statusCode == 404) throw 'The server does not have the money book yet.';
    if (res.statusCode != 200) {
      try {
        final j = jsonDecode(res.body);
        if (j is Map && j['message'] != null) throw j['message'].toString();
      } on FormatException catch (_) {}
      throw 'Server error (${res.statusCode})';
    }
    return jsonDecode(res.body);
  }

  Future<void> _init() async {
    try {
      final shops = await _post(ApiConstants.shopsEndpoint, {});
      _shops = (shops as List).map((e) => Map<String, dynamic>.from(e)).where((s) => Fmt.str(s['s_active_yn']) != 'N').toList()
        ..sort((a, b) => Fmt.str(a['s_name']).compareTo(Fmt.str(b['s_name'])));
      if (_shops.isNotEmpty) _shop = Fmt.toInt(_shops.first['s_id']);
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  (DateTime, DateTime) get _period {
    final now = DateTime.now();
    if (_lastMonth) return (DateTime(now.year, now.month - 1, 1), DateTime(now.year, now.month, 0));
    return (DateTime(now.year, now.month, 1), DateUtils.dateOnly(now));
  }

  Future<void> _load() async {
    if (_shop == 0) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (from, to) = _period;
      final j = await _post(ApiConstants.moneyBookEndpoint,
          {'shop': _shop, 'pot': _pot, 'from_date': Fmt.apiDate(from), 'to_date': Fmt.apiDate(to)});
      if (!mounted) return;
      setState(() {
        _pots = (j['pots'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _rows = (j['rows'] as List).map((e) => Map<String, dynamic>.from(e)).toList().reversed.toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  double get _inHand => _pots.where((p) => p['mp_type'] != 'Owner').fold(0.0, (s, p) => s + Fmt.toDouble(p['mp_balance']));
  Map<String, dynamic>? get _owner => _pots.where((p) => p['mp_type'] == 'Owner').firstOrNull;

  // ─── Entry sheet ───────────────────────────────────────────
  Future<void> _openEntry({int id = 0, String kind = 'Transfer'}) async {
    Map<String, dynamic>? existing;
    if (id > 0) {
      try {
        existing = Map<String, dynamic>.from(await _post(ApiConstants.moneyEntryEndpoint, id));
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
        return;
      }
    }
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EntrySheet(
        shop: _shop,
        pots: _pots.where((p) => p['mp_type'] != 'Owner').toList(),
        existing: existing,
        kind: kind,
        post: _post,
      ),
    );
    if (saved == true) _load();
  }

  void _openNotes() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _NotesScreen(shop: _shop, post: _post)));
  }

  void _openJournal() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _JournalScreen(shop: _shop, post: _post)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Money Book'),
        actions: [
          IconButton(tooltip: 'Notes in hand', icon: const Icon(Icons.payments_outlined), onPressed: _shop == 0 ? null : _openNotes),
          IconButton(tooltip: 'Month-end journal', icon: const Icon(Icons.receipt_long_rounded), onPressed: _shop == 0 ? null : _openJournal),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      floatingActionButton: _shop == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEntry(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Entry'),
            ),
      body: _error != null && _pots.isEmpty
          ? _message(_error!)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                children: [
                  if (_shops.length > 1) _shopPicker(),
                  _summary(),
                  const SizedBox(height: 10),
                  _potGrid(),
                  _potNotes(),
                  const SizedBox(height: 10),
                  _quickActions(),
                  const SizedBox(height: 10),
                  _periodBar(),
                  if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                  if (!_loading && _rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('No movements in this period', style: TextStyle(color: AppTheme.textSecondary))),
                    ),
                  ..._rows.map(_rowTile),
                ],
              ),
            ),
    );
  }

  Widget _message(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.info_outline_rounded, size: 40, color: AppTheme.textMuted),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _init, child: const Text('Try again')),
          ]),
        ),
      );

  Widget _shopPicker() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DropdownButtonFormField<int>(
          initialValue: _shop,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Shop', isDense: true, border: OutlineInputBorder()),
          items: _shops.map((s) => DropdownMenuItem(value: Fmt.toInt(s['s_id']), child: Text(Fmt.str(s['s_name'])))).toList(),
          onChanged: (v) {
            _shop = v ?? 0;
            _pot = 0;
            _load();
          },
        ),
      );

  Widget _summary() {
    final o = _owner;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF0F172A), AppTheme.primaryDark, AppTheme.primary]),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Money in hand & bank', style: TextStyle(color: Colors.white70, fontSize: 12)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(Fmt.money(_inHand), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
        if (o != null)
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Text('Shop owes you', style: TextStyle(color: Color(0xFFFDE68A), fontSize: 12)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(Fmt.money(o['mp_balance'], compact: true),
                    style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
      ]),
    );
  }

  // Notes & coins of the chosen cash pot (Notes in hand).
  List<Map<String, dynamic>> _potNoteRows = [];
  List<Map<String, dynamic>> _potNotePots = [];
  bool _potNotesLoading = false;

  Future<void> _loadPotNotes() async {
    setState(() => _potNotesLoading = true);
    try {
      final j = await _post(ApiConstants.moneyNotesEndpoint, {'shop': _shop});
      if (!mounted) return;
      setState(() {
        _potNotePots = (j['pots'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _potNoteRows = (j['rows'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _potNotesLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _potNotesLoading = false);
    }
  }

  Widget _potNotes() {
    final p = _pots.where((x) => Fmt.toInt(x['mp_id']) == _pot).firstOrNull;
    if (p == null) return const SizedBox.shrink();
    final type = Fmt.str(p['mp_type']);
    final isCash = const ['Cash', 'Change', 'Petty', 'Savings'].contains(type);
    final notes = _potNoteRows.where((n) => Fmt.toInt(n['mp_id']) == _pot).toList();
    final total = notes.fold(0.0, (s, n) => s + Fmt.toDouble(n['amount']));
    final pieces = notes.fold(0, (s, n) => s + Fmt.toInt(n['c']));
    final book = Fmt.toDouble(p['mp_balance']);
    final known = _potNotePots.any((x) => Fmt.toInt(x['mp_id']) == _pot);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.05),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.payments_outlined, size: 18, color: AppTheme.primary),
          const SizedBox(width: 6),
          Expanded(child: Text('Notes & coins in ${Fmt.str(p['mp_name'])}', style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
          if (notes.isNotEmpty) Text('$pieces · ${Fmt.money(total, compact: true)}', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ]),
        const SizedBox(height: 6),
        if (!isCash)
          Text(type == 'Bank' ? 'Bank money has no notes.' : 'The owner\'s money is an amount owed, not notes.',
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary))
        else if (_potNotesLoading && !known)
          const Text('Loading…', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary))
        else if (notes.isEmpty)
          const Text('Not counted by notes yet — count them in Pots & opening on the web.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary))
        else ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: notes.map((n) {
              final coin = n['t'] == 'C';
              final c = Fmt.toInt(n['c']);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: coin ? Colors.orange.withValues(alpha: 0.12) : AppTheme.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('₹${Fmt.toDouble(n['d']).toStringAsFixed(0)}${coin ? ' coin' : ''} × $c',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600,
                        color: c < 0 ? AppTheme.danger : (coin ? Colors.orange.shade800 : AppTheme.success))),
              );
            }).toList(),
          ),
          if ((book - total).abs() >= 0.01)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Money book ${Fmt.money(book)} vs notes ${Fmt.money(total)}: ${Fmt.money(book - total)} moved without a note count.',
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF8A5A00))),
            ),
        ],
      ]),
    );
  }

  Widget _potGrid() => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 600 ? 4 : (c.maxWidth > 380 ? 3 : 2);
        final w = (c.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _pots.map((p) {
            final id = Fmt.toInt(p['mp_id']);
            final type = Fmt.str(p['mp_type']);
            final bal = Fmt.toDouble(p['mp_balance']);
            final active = _pot == id;
            return SizedBox(
              width: w,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  _pot = active ? 0 : id;
                  _load();
                  if (!active && const ['Cash', 'Change', 'Petty', 'Savings'].contains(type)) _loadPotNotes();
                },
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: active ? _potColor(type).withValues(alpha: 0.12) : AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: active ? _potColor(type) : AppTheme.border),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(_potIcon(type), size: 16, color: _potColor(type)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(Fmt.str(p['mp_name']), maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(Fmt.money(bal, compact: true),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: bal < 0 ? AppTheme.danger : AppTheme.textPrimary)),
                    ),
                    if (type == 'Owner') const Text('owed to you', style: TextStyle(fontSize: 10, color: Color(0xFFB45309))),
                  ]),
                ),
              ),
            );
          }).toList(),
        );
      });

  Widget _quickActions() => Wrap(spacing: 8, runSpacing: 6, children: [
        ActionChip(avatar: const Icon(Icons.payments_outlined, size: 18), label: const Text('Notes in hand'), onPressed: _openNotes),
        ActionChip(avatar: const Icon(Icons.swap_horiz_rounded, size: 18), label: const Text('Transfer'), onPressed: () => _openEntry()),
        ActionChip(
            avatar: const Icon(Icons.person_rounded, size: 18),
            label: const Text('Paid with my money'),
            onPressed: () => _openEntry(kind: 'Own money spent')),
        ActionChip(avatar: const Icon(Icons.reply_rounded, size: 18), label: const Text('Pay me back'), onPressed: () => _openEntry(kind: 'Repay owner')),
      ]);

  Widget _periodBar() {
    final pot = _pots.where((p) => Fmt.toInt(p['mp_id']) == _pot).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Expanded(
          child: Text(pot == null ? 'All pots' : Fmt.str(pot['mp_name']),
              style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
        ),
        SegmentedButton<bool>(
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: false, label: Text('This month')),
            ButtonSegment(value: true, label: Text('Last month')),
          ],
          selected: {_lastMonth},
          onSelectionChanged: (s) {
            _lastMonth = s.first;
            _load();
          },
        ),
      ]),
    );
  }

  Widget _rowTile(Map<String, dynamic> r) {
    final inn = Fmt.toDouble(r['mv_in']);
    final out = Fmt.toDouble(r['mv_out']);
    final entry = Fmt.toInt(r['mv_entry']);
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        onTap: entry > 0 ? () => _openEntry(id: entry) : null,
        leading: Icon(_potIcon(Fmt.str(r['mp_type'])), color: _potColor(Fmt.str(r['mp_type']))),
        title: Text('${Fmt.str(r['mv_type'])} · ${Fmt.str(r['mp_name'])}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${Fmt.day(r['mv_date'])} · ${Fmt.str(r['mv_description'])}', maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(inn > 0 ? '+${Fmt.money(inn, compact: true)}' : '−${Fmt.money(out, compact: true)}',
              style: TextStyle(fontWeight: FontWeight.w800, color: inn > 0 ? AppTheme.success : AppTheme.danger)),
          Text(Fmt.money(r['mv_balance'], compact: true), style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
        ]),
      ),
    );
  }
}

/// New / edit money entry.
class _EntrySheet extends StatefulWidget {
  final int shop;
  final List<Map<String, dynamic>> pots;
  final Map<String, dynamic>? existing;
  final String kind;
  final Future<dynamic> Function(String, dynamic) post;
  const _EntrySheet({required this.shop, required this.pots, required this.existing, required this.kind, required this.post});

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late String _kind;
  late DateTime _date;
  int? _from, _to;
  final _amount = TextEditingController();
  final _remarks = TextEditingController();
  bool _saving = false;
  // Count by notes: key 'N500' / 'C5' → count. Empty = amount typed by hand.
  final Map<String, int> _notes = {};
  // Transfer between cash pots that changes notes: notes put into the to pot (empty / _sameNotes = the same notes).
  final Map<String, int> _toNotes = {};
  bool _sameNotes = true;
  bool _counting = false;
  // Notes each cash pot holds now (Notes in hand): pot id → 'N500' → count.
  Map<int, Map<String, int>> _have = {};

  double _total(Map<String, int> m) => _denoms.fold(0.0, (s, d) => s + (m['${d.$1}${d.$2}'] ?? 0) * d.$2);
  double get _notesTotal => _total(_notes);

  String? _json(Map<String, int> m) {
    final used = _denoms.where((d) => (m['${d.$1}${d.$2}'] ?? 0) > 0)
        .map((d) => {'t': d.$1, 'd': d.$2, 'c': m['${d.$1}${d.$2}']}).toList();
    return used.isEmpty ? null : jsonEncode(used);
  }

  String? get _notesJson => _json(_notes);

  bool _isCash(int? pot) => widget.pots.any((p) => Fmt.toInt(p['mp_id']) == pot && const ['Cash', 'Change', 'Petty', 'Savings'].contains(p['mp_type']));
  bool get _bothSides => _kind == 'Transfer' && _isCash(_from) && _isCash(_to);
  String _potName(int? id) => Fmt.str(widget.pots.where((p) => Fmt.toInt(p['mp_id']) == id).firstOrNull?['mp_name']);

  Future<void> _loadHave() async {
    try {
      final j = await widget.post(ApiConstants.moneyNotesEndpoint, {'shop': widget.shop});
      final have = <int, Map<String, int>>{};
      for (final p in (j['pots'] as List)) {
        have[Fmt.toInt(p['mp_id'])] = {};
      }
      for (final n in (j['rows'] as List)) {
        have.putIfAbsent(Fmt.toInt(n['mp_id']), () => {})['${n['t']}${Fmt.toDouble(n['d']).toStringAsFixed(0)}'] = Fmt.toInt(n['c']);
      }
      if (mounted) setState(() => _have = have);
    } catch (_) {}
  }

  static void _readNotes(dynamic json, Map<String, int> into) {
    try {
      final saved = json == null ? const [] : jsonDecode(Fmt.str(json)) as List;
      for (final n in saved) {
        final c = Fmt.toInt(n['c']);
        if (c > 0) into['${n['t']}${Fmt.toInt(n['d'])}'] = c;
      }
    } catch (_) {}
  }

  String get _notesLine => _denoms.where((d) => (_notes['${d.$1}${d.$2}'] ?? 0) > 0)
      .map((d) => '${d.$2}${d.$1 == 'C' ? ' coin' : ''} × ${_notes['${d.$1}${d.$2}']}').join(' · ');

  void _setNote(String key, String v) {
    final c = int.tryParse(v.trim()) ?? 0;
    setState(() {
      if (c > 0) {
        _notes[key] = c;
      } else {
        _notes.remove(key);
      }
      if (_notes.isNotEmpty) _amount.text = _notesTotal.toStringAsFixed(2);
    });
  }

  int get _id => Fmt.toInt(widget.existing?['me_id']);
  _Kind get _def => _kinds.firstWhere((k) => k.kind == _kind, orElse: () => _kinds.first);
  int? get _cash => widget.pots.where((p) => p['mp_type'] == 'Cash').map((p) => Fmt.toInt(p['mp_id'])).firstOrNull;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e != null ? Fmt.str(e['me_kind']) : widget.kind;
    _date = Fmt.date(e?['me_date']) ?? DateUtils.dateOnly(DateTime.now());
    _from = Fmt.toInt(e?['me_from_pot']) > 0 ? Fmt.toInt(e?['me_from_pot']) : null;
    _to = Fmt.toInt(e?['me_to_pot']) > 0 ? Fmt.toInt(e?['me_to_pot']) : null;
    if (e != null) {
      _amount.text = Fmt.toDouble(e['me_amount']).toStringAsFixed(2);
      _remarks.text = Fmt.str(e['me_remarks']);
      _readNotes(e['me_denoms'], _notes);
      _readNotes(e['me_to_denoms'], _toNotes);
      _sameNotes = _toNotes.isEmpty;
    }
    _setKind(_kind);
    _loadHave();
  }

  @override
  void dispose() {
    _amount.dispose();
    _remarks.dispose();
    super.dispose();
  }

  void _setKind(String k) {
    _kind = k;
    if (!_def.from) {
      _from = null;
    } else {
      _from ??= _cash;
    }
    if (!_def.to) {
      _to = null;
    } else if (_to == null || _to == _from) {
      _to = widget.pots.map((p) => Fmt.toInt(p['mp_id'])).where((id) => id != _from).firstOrNull;
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    if (amount <= 0) return _toast('Please enter the amount');
    if (_notes.isNotEmpty && _bothSides && !_sameNotes && _toNotes.isNotEmpty && _total(_toNotes) != _notesTotal) {
      return _toast('Notes put in (${Fmt.money(_total(_toNotes))}) must add up to the notes taken out (${Fmt.money(_notesTotal)})');
    }
    if (_def.from && _from == null) return _toast('Choose where the money comes from');
    if (_def.to && _to == null) return _toast('Choose where the money goes');
    setState(() => _saving = true);
    try {
      final r = await widget.post(ApiConstants.moneyEntrySaveEndpoint, {
        'me_id': _id,
        'me_shop': widget.shop,
        'me_date': Fmt.apiDate(_date),
        'me_kind': _kind,
        'me_from_pot': _from,
        'me_to_pot': _to,
        'me_amount': amount,
        'me_remarks': _remarks.text.trim(),
        'me_denoms': _notesJson,
        'me_to_denoms': _notes.isNotEmpty && _bothSides && !_sameNotes ? _json(_toNotes) : null,
      });
      if (!mounted) return;
      if (Fmt.toInt(r['id']) > 0) {
        Navigator.pop(context, true);
      } else {
        _toast(Fmt.str(r['message']));
      }
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this entry?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete', style: TextStyle(color: AppTheme.danger))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await widget.post(ApiConstants.moneyEntryDeleteEndpoint, _id);
      if (!mounted) return;
      if (Fmt.toInt(r['id']) > 0) {
        Navigator.pop(context, true);
      } else {
        _toast(Fmt.str(r['message']));
      }
    } catch (e) {
      _toast(e.toString());
    }
  }

  Widget _potField(String label, int? value, ValueChanged<int?> onChanged, {int? exclude}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<int>(
          key: ValueKey('$label-$_kind-$exclude'),
          initialValue: widget.pots.any((p) => Fmt.toInt(p['mp_id']) == value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
          items: widget.pots
              .where((p) => Fmt.toInt(p['mp_id']) != exclude)
              .map((p) => DropdownMenuItem(
                  value: Fmt.toInt(p['mp_id']),
                  child: Text('${Fmt.str(p['mp_name'])}  (${Fmt.money(p['mp_balance'], compact: true)})', overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: onChanged,
        ),
      );

  /// One column of notes and coins; [have] = what the pot holds now (shown as "of n", red when more is taken).
  Widget _noteGrid(Map<String, int> notes, String tag, ValueChanged<(String, String)> onChanged, {Map<String, int>? have}) =>
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 420 ? 2 : 1;
        final w = (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(spacing: 12, runSpacing: 6, children: _denoms.map((d) {
          final key = '${d.$1}${d.$2}';
          final count = notes[key] ?? 0;
          final h = have?[key] ?? (have != null ? 0 : null);
          return SizedBox(
            width: w,
            child: Row(children: [
              SizedBox(
                width: 72,
                child: Text('₹${d.$2}${d.$1 == 'C' ? ' coin' : ''}',
                    style: TextStyle(fontWeight: FontWeight.w600, color: d.$1 == 'C' ? Colors.orange.shade800 : AppTheme.success)),
              ),
              const Text('×  ', style: TextStyle(color: AppTheme.textSecondary)),
              SizedBox(
                width: 64,
                child: TextFormField(
                  key: ValueKey('note-$tag-$key'),
                  initialValue: count > 0 ? '$count' : '',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.right,
                  decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                  onChanged: (v) => onChanged((key, v)),
                ),
              ),
              if (h != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text('of $h',
                      style: TextStyle(fontSize: 11, color: count > h ? AppTheme.danger : AppTheme.textSecondary, fontWeight: count > h ? FontWeight.bold : null)),
                ),
              Expanded(
                child: Text(Fmt.money(count * d.$2, compact: true),
                    textAlign: TextAlign.right, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.textSecondary)),
              ),
            ]),
          );
        }).toList());
      });

  void _setToNote(String key, String v) {
    final c = int.tryParse(v.trim()) ?? 0;
    setState(() => c > 0 ? _toNotes[key] = c : _toNotes.remove(key));
  }

  Widget _noteCounter() {
    final outPot = _def.from ? _from : null;
    final title = _def.from ? 'Notes out of ${_potName(_from)}' : (_def.to ? 'Notes into ${_potName(_to)}' : 'Notes');
    final toTotal = _total(_toNotes);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.05),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        _noteGrid(_notes, 'out', (r) => _setNote(r.$1, r.$2), have: _isCash(outPot) ? _have[outPot] : null),
        Align(alignment: Alignment.centerRight, child: Text('Total ${Fmt.money(_notesTotal)}', style: const TextStyle(fontWeight: FontWeight.bold))),
        if (_bothSides) ...[
          const Divider(height: 18),
          Row(children: [
            Expanded(child: Text('Notes into ${_potName(_to)}', style: const TextStyle(fontWeight: FontWeight.w600))),
            const Text('Same notes', style: TextStyle(fontSize: 12)),
            Switch(value: _sameNotes, onChanged: (v) => setState(() => _sameNotes = v)),
          ]),
          if (_sameNotes)
            const Text('The same notes go in. Switch off to change notes, e.g. one ₹500 out, five ₹100 in.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary))
          else ...[
            _noteGrid(_toNotes, 'in', (r) => _setToNote(r.$1, r.$2)),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Total ${Fmt.money(toTotal)}${toTotal != _notesTotal ? ' · must be ${Fmt.money(_notesTotal)}' : ''}',
                style: TextStyle(fontWeight: FontWeight.bold, color: toTotal != _notesTotal ? AppTheme.danger : null),
              ),
            ),
          ],
        ],
        Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() => _counting = false), child: const Text('Done'))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(_id > 0 ? 'Edit entry #$_id' : 'New money entry', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _kinds
                .map((k) => ChoiceChip(
                      avatar: Icon(k.icon, size: 16),
                      label: Text(k.label),
                      selected: _kind == k.kind,
                      onSelected: (_) => setState(() => _setKind(k.kind)),
                    ))
                .toList(),
          ),
          const SizedBox(height: 6),
          Text(_def.hint, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: InkWell(
                onTap: () async {
                  final d = await showDatePicker(
                      context: context, initialDate: _date, firstDate: DateTime(2026), lastDate: DateTime.now());
                  if (d != null) setState(() => _date = d);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Date', border: OutlineInputBorder(), isDense: true),
                  child: Text(Fmt.day(_date)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'Amount', border: OutlineInputBorder(), isDense: true),
                onChanged: (_) {
                  if (_notes.isNotEmpty) {
                    setState(() {
                      _notes.clear();
                      _toNotes.clear();
                    });
                  }
                },
              ),
            ),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _counting = !_counting),
              icon: Icon(_counting ? Icons.expand_less : Icons.payments_outlined),
              label: Text(_counting ? 'Close note count' : (_notes.isEmpty ? 'Count by notes' : _notesLine), overflow: TextOverflow.ellipsis),
            ),
          ),
          if (_counting) _noteCounter(),
          const SizedBox(height: 8),
          if (_def.from) _potField('From', _from, (v) => setState(() => _from = v)),
          if (_def.to) _potField('To', _to, (v) => setState(() => _to = v), exclude: _from),
          TextField(
            controller: _remarks,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: _kind == 'Own money spent' ? 'What did you pay for? (supplier, bill no …)' : 'Remarks',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          Row(children: [
            if (_id > 0) TextButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline, color: AppTheme.danger), label: const Text('Delete')),
            const Spacer(),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
              label: const Text('Save'),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Month-end journal: vouchers to enter in the offline ERP, and pot balances on the last day.
class _JournalScreen extends StatefulWidget {
  final int shop;
  final Future<dynamic> Function(String, dynamic) post;
  const _JournalScreen({required this.shop, required this.post});

  @override
  State<_JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<_JournalScreen> {
  late DateTime _month;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _lines = [];
  List<Map<String, dynamic>> _pots = [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month - 1, 1);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final m = '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
      final j = await widget.post(ApiConstants.moneyJournalEndpoint, {'shop': widget.shop, 'month': m});
      if (!mounted) return;
      setState(() {
        _lines = (j['rows'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _pots = (j['pots'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _shift(int months) {
    _month = DateTime(_month.year, _month.month + months, 1);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final vouchers = <int, List<Map<String, dynamic>>>{};
    for (final l in _lines) {
      vouchers.putIfAbsent(Fmt.toInt(l['je_voucher']), () => []).add(l);
    }
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return Scaffold(
      appBar: AppBar(title: const Text('Month-end journal')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: Text('${months[_month.month - 1]} ${_month.year}',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
        ]),
        const Text('Enter these vouchers in the offline ERP, dated the last day of the month. Purchase money has its own journal.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        const SizedBox(height: 8),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: AppTheme.danger))),
        if (!_loading && _error == null && vouchers.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Nothing to post for this month'))),
        ...vouchers.entries.map((v) {
          final first = v.value.first;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('#${v.key} ${Fmt.str(first['je_voucher_type'])} · ${Fmt.str(first['je_section'])}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(Fmt.day(first['je_date']), style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                const Divider(height: 12),
                ...v.value.map((l) {
                  final dr = Fmt.toDouble(l['je_debit']);
                  return Padding(
                    padding: EdgeInsets.only(left: dr > 0 ? 0 : 18, bottom: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${dr > 0 ? 'Dr' : 'Cr'}  ${Fmt.str(l['je_account'])}',
                              style: TextStyle(fontWeight: dr > 0 ? FontWeight.w700 : FontWeight.w500)),
                          Text(Fmt.str(l['je_narration']),
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                        ]),
                      ),
                      Text(Fmt.money(dr > 0 ? dr : l['je_credit'], compact: true), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  );
                }),
              ]),
            ),
          );
        }),
        if (_pots.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('Balances on the last day', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          ..._pots.map((p) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_potIcon(Fmt.str(p['mp_type'])), color: _potColor(Fmt.str(p['mp_type']))),
                title: Text(Fmt.str(p['mp_name'])),
                subtitle: Text(Fmt.str(p['mp_ledger_name'])),
                trailing: Text('${Fmt.money(p['mp_balance'], compact: true)}${p['mp_type'] == 'Owner' ? ' Cr' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              )),
        ],
      ]),
    );
  }
}

/// Notes in hand: how many of each note / coin every cash pot holds now
/// (last count of the pot + money entries counted by notes after it).
class _NotesScreen extends StatefulWidget {
  final int shop;
  final Future<dynamic> Function(String, dynamic) post;
  const _NotesScreen({required this.shop, required this.post});

  @override
  State<_NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<_NotesScreen> {
  List<Map<String, dynamic>> _pots = [];
  List<Map<String, dynamic>> _notes = [];
  bool _loading = true;
  String? _error;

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
      final j = await widget.post(ApiConstants.moneyNotesEndpoint, {'shop': widget.shop});
      if (!mounted) return;
      setState(() {
        _pots = (j['pots'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _notes = (j['rows'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _of(int pot) => _notes.where((n) => Fmt.toInt(n['mp_id']) == pot).toList();

  String _face(Map<String, dynamic> n) => '₹${Fmt.toDouble(n['d']).toStringAsFixed(0)}${n['t'] == 'C' ? ' coin' : ''}';

  @override
  Widget build(BuildContext context) {
    final total = _pots.fold(0.0, (s, p) => s + Fmt.toDouble(p['notes_total']));
    // All pots together, per note / coin.
    final all = <String, (String, double, int)>{};
    for (final n in _notes) {
      final key = '${n['t']}${Fmt.toDouble(n['d'])}';
      final prev = all[key];
      all[key] = (Fmt.str(n['t']), Fmt.toDouble(n['d']), (prev?.$3 ?? 0) + Fmt.toInt(n['c']));
    }
    final allList = all.values.where((v) => v.$3 != 0).toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) * -1 : b.$2.compareTo(a.$2));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes in hand'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
                    Card(
                      color: AppTheme.primary,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('Notes & coins in all cash pots', style: TextStyle(color: Colors.white70, fontSize: 12)),
                          Text(Fmt.money(total), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                          if (allList.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: allList
                                  .map((v) => Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                                        child: Text('₹${v.$2.toStringAsFixed(0)}${v.$1 == 'C' ? ' coin' : ''} × ${v.$3}',
                                            style: const TextStyle(color: Colors.white, fontSize: 12)),
                                      ))
                                  .toList(),
                            ),
                          ],
                        ]),
                      ),
                    ),
                    ..._pots.map(_potCard),
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text(
                        'Notes in hand = the last count of the pot (opening count; the cash box uses the last Daily Cash count) '
                        'plus money entries counted by notes after it.',
                        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                    ),
                  ]),
                ),
    );
  }

  Widget _potCard(Map<String, dynamic> p) {
    final id = Fmt.toInt(p['mp_id']);
    final notes = _of(id);
    final type = Fmt.str(p['mp_type']);
    final book = Fmt.toDouble(p['mp_balance']);
    final counted = Fmt.toDouble(p['notes_total']);
    final diff = book - counted;
    final hasCount = Fmt.toInt(p['counted']) == 1 || notes.isNotEmpty;
    final pieces = notes.fold(0, (s, n) => s + Fmt.toInt(n['c']));
    final date = Fmt.date(p['count_date']);
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(_potIcon(type), color: _potColor(type), size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(Fmt.str(p['mp_name']), style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
            Text('Book ${Fmt.money(book, compact: true)}', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          ]),
          const SizedBox(height: 6),
          if (!hasCount)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Not counted yet. Count the notes in Pots & opening on the web.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
            )
          else ...[
            ...notes.map((n) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    SizedBox(
                      width: 90,
                      child: Text(_face(n),
                          style: TextStyle(fontWeight: FontWeight.w600, color: n['t'] == 'C' ? Colors.orange.shade800 : AppTheme.success)),
                    ),
                    Expanded(child: Text('× ${Fmt.toInt(n['c'])}', style: TextStyle(color: Fmt.toInt(n['c']) < 0 ? AppTheme.danger : null))),
                    Text(Fmt.money(n['amount'], compact: true)),
                  ]),
                )),
            const Divider(height: 14),
            Row(children: [
              Expanded(child: Text('$pieces notes & coins', style: const TextStyle(fontWeight: FontWeight.bold))),
              Text(Fmt.money(counted), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
            if (diff.abs() >= 0.01)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: AppTheme.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                child: Text(
                  '${diff > 0 ? 'Money book has' : 'Notes are'} ${Fmt.money(diff.abs())} more: money moved without a note count. Count again to match.',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              '${Fmt.str(p['count_kind'])}${date != null ? ' ${Fmt.day(date)}' : ''}'
              '${Fmt.toInt(p['entries_counted']) > 0 ? ' + ${Fmt.toInt(p['entries_counted'])} entries counted by notes' : ''}',
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ],
        ]),
      ),
    );
  }
}
