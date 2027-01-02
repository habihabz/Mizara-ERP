import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/purchase_model.dart';
import '../../providers/staff_provider.dart';
import '../purchase/purchase_form_screen.dart' show PurchaseNotesSheet, notesLine, notesTotal, readNotes;

/// Salary advance: paid from a money book pot of the staff member's [shop] (0 = every shop's), the owner's money or a bank.
/// Cash pots are paid by counting notes; their total is the amount. Writes mode, account, pot, denoms and amount of [entry].
/// Same rules as the web form. Use a new key when the shop changes.
class AdvancePayField extends StatefulWidget {
  final AdvanceEntry entry;
  final int shop;
  final List<Lookup> banks;
  final VoidCallback onChanged;
  final Future<http.Response> Function(String endpoint, Object body)? post; // tests only; default ApiService.post
  const AdvancePayField({super.key, required this.entry, required this.shop, required this.banks, required this.onChanged, this.post});

  @override
  State<AdvancePayField> createState() => _AdvancePayFieldState();
}

class _AdvancePayFieldState extends State<AdvancePayField> {
  static const _cashTypes = ['Cash', 'Change', 'Petty', 'Savings'];

  List<Map<String, dynamic>> _pots = [];
  List<Map<String, dynamic>> _notes = []; // notes each pot holds now
  bool _loading = true;
  bool _failed = false;

  AdvanceEntry get _a => widget.entry;
  late final int? _savedPot = _a.id > 0 ? _a.pot : null;
  late final Map<String, int> _savedNotes = readNotes(_a.id > 0 ? _a.denoms : null);
  // entry saved without notes: its amount stays when none are entered
  late final double _oldAmount = _a.id > 0 && _a.mode == 'Cash' && _a.denoms == null ? _a.amount : 0;
  late final _amount = TextEditingController(text: _a.amount > 0 ? _a.amount.toStringAsFixed(2) : '');

  @override
  void initState() {
    super.initState();
    // read the saved values before anything changes them
    _savedPot;
    _savedNotes;
    _oldAmount;
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<http.Response> _post(String endpoint) {
    final body = {'shop': widget.shop};
    return widget.post?.call(endpoint, body) ?? ApiService.post(endpoint, body: body);
  }

  Future<void> _load() async {
    _failed = false;
    try {
      final res = await _post(ApiConstants.moneyPotsEndpoint);
      if (!mounted) return;
      if (res.statusCode != 200) throw Exception(res.statusCode);
      _pots = (jsonDecode(res.body) as List).map((e) => Map<String, dynamic>.from(e)).where((p) => p['mp_type'] != 'Bank').toList();
      if (_a.mode == 'Cash' && _pot == null) {
        final box = widget.shop > 0 ? _pots.where((p) => p['mp_type'] == 'Cash').firstOrNull : null;
        _a.pot = box == null ? null : Fmt.toInt(box['mp_id']);
      }
      if (_byNotes) _applyNotes(_a.denoms);
    } catch (_) {
      _failed = true;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    widget.onChanged();
    try {
      final res = await _post(ApiConstants.moneyNotesEndpoint);
      if (res.statusCode == 200 && mounted) {
        final rows = (jsonDecode(res.body)['rows'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e)).toList();
        setState(() => _notes = rows);
      }
    } catch (_) {} // the Have column is only a help
  }

  Map<String, dynamic>? get _pot => _a.mode == 'Cash' ? _pots.where((p) => Fmt.toInt(p['mp_id']) == _a.pot).firstOrNull : null;
  bool get _byNotes => _cashTypes.contains(_pot?['mp_type']);

  void _applyNotes(String? json) {
    _a.denoms = json;
    _a.amount = json == null ? _oldAmount : notesTotal(json);
  }

  void _choose(String? v) {
    if (v == null) return;
    final id = int.parse(v.substring(1));
    setState(() {
      _a.mode = v.startsWith('B') ? 'Bank' : 'Cash';
      _a.account = v.startsWith('B') ? id : null;
      _a.pot = v.startsWith('B') ? null : id;
      if (_byNotes) {
        _applyNotes(_a.denoms);
      } else {
        _a.denoms = null;
        _amount.text = _a.amount > 0 ? _a.amount.toStringAsFixed(2) : '';
      }
    });
    widget.onChanged();
  }

  Future<void> _count() async {
    final id = _a.pot;
    final rows = _notes.where((n) => Fmt.toInt(n['mp_id']) == id);
    final have = {for (final n in rows) '${n['t']}${Fmt.toDouble(n['d']).round()}': Fmt.toInt(n['c'])};
    // an entry being edited has already taken its own notes off the pot
    if (rows.isNotEmpty && _savedPot == id) {
      _savedNotes.forEach((k, c) => have[k] = (have[k] ?? 0) + c);
    }
    final json = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PurchaseNotesSheet(title: 'Notes paid from ${Fmt.str(_pot?['mp_name'])}', initial: _a.denoms, have: have),
    );
    if (json == null || !mounted) return;
    setState(() => _applyNotes(json.isEmpty ? null : json));
    widget.onChanged();
  }

  String _label(Map<String, dynamic> p) =>
      (p['mp_type'] == 'Owner' ? 'My own money (owner)' : '${Fmt.str(p['mp_name'])}  (${Fmt.money(p['mp_balance'], compact: true)})') +
      (widget.shop > 0 ? '' : ' · ${Fmt.str(p['mp_shop_name'])}');

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Padding(padding: EdgeInsets.only(bottom: 12), child: LinearProgressIndicator());
    final bank = _a.mode == 'Bank' && widget.banks.any((b) => b.id == _a.account);
    final from = bank ? 'B${_a.account}' : (_pot == null ? null : 'P${_a.pot}');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_failed)
        Row(children: [
          const Expanded(child: Text('Could not load the money book pots', style: TextStyle(color: AppTheme.danger))),
          TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: const Text('Try again')),
        ]),
      DropdownButtonFormField<String>(
        key: ValueKey('from${widget.banks.length}'),
        initialValue: from,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Paid from (money book) *', border: OutlineInputBorder()),
        items: [
          ..._pots.map((p) => DropdownMenuItem(value: 'P${Fmt.toInt(p['mp_id'])}', child: Text(_label(p), overflow: TextOverflow.ellipsis))),
          ...widget.banks.map((b) => DropdownMenuItem(value: 'B${b.id}', child: Text('Bank: ${b.name}', overflow: TextOverflow.ellipsis))),
        ],
        onChanged: _choose,
      ),
      const SizedBox(height: 12),
      if (_byNotes) ...[
        OutlinedButton.icon(
          onPressed: _count,
          icon: const Icon(Icons.payments_outlined),
          label: Text(_a.denoms == null ? 'Enter the notes paid *' : notesLine(_a.denoms), textAlign: TextAlign.center),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 12),
          child: Text('Advance ${Fmt.money(_a.amount)}', style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      ] else if (from != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount *', border: OutlineInputBorder()),
            onChanged: (v) {
              _a.amount = double.tryParse(v.trim()) ?? 0;
              widget.onChanged();
            },
          ),
        ),
    ]);
  }
}
