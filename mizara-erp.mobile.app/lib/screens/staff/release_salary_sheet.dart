import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/purchase_model.dart';
import '../../providers/staff_provider.dart';
import '../purchase/purchase_form_screen.dart' show PurchaseNotesSheet, notesLine, notesTotal;

/// How a salary is paid: from a money book [pot] (with the notes handed over) or a bank [account].
class SalaryPayment {
  final int? pot;
  final int? account;
  final String? denoms;
  final double amount;
  final DateTime date;
  final String remarks;
  final String? extraType; // Incentive / Bonus: what the money above the net is added as
  const SalaryPayment({this.pot, this.account, this.denoms, required this.amount, required this.date, this.remarks = '', this.extraType});
}

/// Money paid above the net (rounded to paise): it is added to the month as incentive or bonus (asked). Negative = still to pay.
double salaryExtra(double paid, double net) => ((paid - net) * 100).round() / 100;

/// Release a salary: paid from a money book pot or a bank account; cash pots are paid by counting notes.
/// Returns a [SalaryPayment], null = cancelled. Same rules as the web Salary Sheet.
class ReleaseSalarySheet extends StatefulWidget {
  final SalaryRow row;
  final DateTime month;
  final List<Lookup> banks;
  final Future<http.Response> Function(String endpoint, Object body)? post; // tests only; default ApiService.post
  const ReleaseSalarySheet({super.key, required this.row, required this.month, required this.banks, this.post});

  @override
  State<ReleaseSalarySheet> createState() => _ReleaseSalarySheetState();
}

class _ReleaseSalarySheetState extends State<ReleaseSalarySheet> {
  static const _cashTypes = ['Cash', 'Change', 'Petty', 'Savings'];

  List<Map<String, dynamic>> _pots = [];
  List<Map<String, dynamic>> _notes = []; // notes each pot holds now
  bool _loading = true;
  String? _error;
  String? _from; // 'P<pot id>' or 'B<bank account id>'
  String? _denoms;
  DateTime _paid = DateTime.now();
  late final _amount = TextEditingController(text: widget.row.net > 0 ? widget.row.net.toStringAsFixed(2) : '0');
  final _remarks = TextEditingController();

  bool get _owes => widget.row.net < 0;

  @override
  void initState() {
    super.initState();
    if (_owes) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<http.Response> _post(String endpoint, Object body) => widget.post?.call(endpoint, body) ?? ApiService.post(endpoint, body: body);

  Future<void> _load() async {
    final body = {'shop': widget.row.shop};
    try {
      final res = await _post(ApiConstants.moneyPotsEndpoint, body);
      if (!mounted) return;
      if (res.statusCode != 200) throw Exception(res.statusCode);
      _pots = (jsonDecode(res.body) as List).map((e) => Map<String, dynamic>.from(e)).where((p) => p['mp_type'] != 'Bank').toList();
      final box = _pots.where((p) => p['mp_type'] == 'Cash').firstOrNull;
      if (widget.row.shop > 0 && box != null) _from ??= 'P${Fmt.toInt(box['mp_id'])}';
    } catch (_) {
      _error = 'Could not load the money book pots';
    }
    if (!mounted) return;
    setState(() => _loading = false);
    try {
      final res = await _post(ApiConstants.moneyNotesEndpoint, body);
      if (res.statusCode == 200 && mounted) {
        final rows = (jsonDecode(res.body)['rows'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e)).toList();
        setState(() => _notes = rows);
      }
    } catch (_) {} // the Have column is only a help
  }

  Map<String, dynamic>? get _pot => _pots.where((p) => 'P${Fmt.toInt(p['mp_id'])}' == _from).firstOrNull;
  bool get _byNotes => _cashTypes.contains(_pot?['mp_type']);
  double get _paidAmount => _owes ? 0 : (_byNotes ? notesTotal(_denoms) : (double.tryParse(_amount.text.trim()) ?? 0));

  String _potLabel(Map<String, dynamic> p) =>
      (p['mp_type'] == 'Owner' ? 'My own money (owner)' : '${Fmt.str(p['mp_name'])}  (${Fmt.money(p['mp_balance'], compact: true)})') +
      (widget.row.shop > 0 ? '' : ' · ${Fmt.str(p['mp_shop_name'])}');

  Future<void> _count() async {
    final id = Fmt.toInt(_pot?['mp_id']);
    final json = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PurchaseNotesSheet(
        title: 'Notes paid from ${Fmt.str(_pot?['mp_name'])} · net ${Fmt.money(widget.row.net)}',
        initial: _denoms,
        have: {
          for (final n in _notes)
            if (Fmt.toInt(n['mp_id']) == id) '${n['t']}${Fmt.toDouble(n['d']).round()}': Fmt.toInt(n['c']),
        },
      ),
    );
    if (json != null && mounted) setState(() => _denoms = json.isEmpty ? null : json);
  }

  Future<void> _submit() async {
    final extra = _owes ? 0.0 : salaryExtra(_paidAmount, widget.row.net);
    String? extraType;
    if (extra > 0) {
      extraType = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${Fmt.money(extra)} more than the salary'),
          content: Text('Net ${Fmt.money(widget.row.net)}, paid ${Fmt.money(_paidAmount)}. Add the extra to incentive or bonus?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton.tonal(onPressed: () => Navigator.pop(ctx, 'Bonus'), child: const Text('Bonus')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'Incentive'), child: const Text('Incentive')),
          ],
        ),
      );
      if (extraType == null || !mounted) return;
    }
    Navigator.pop(
      context,
      SalaryPayment(
        pot: _owes ? null : (_pot == null ? null : Fmt.toInt(_pot!['mp_id'])),
        account: !_owes && (_from?.startsWith('B') ?? false) ? int.parse(_from!.substring(1)) : null,
        denoms: !_owes && _byNotes ? _denoms : null,
        amount: _paidAmount,
        date: _paid,
        remarks: _remarks.text.trim(),
        extraType: extraType,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final extra = _owes ? 0.0 : salaryExtra(_paidAmount, r.net);
    final ready = _owes || (_from != null && extra >= 0);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Release ${r.name} · ${StaffProvider.monthLabel(widget.month)}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 4),
        Text('Net ${Fmt.money(r.net)}. The figures are frozen as a payslip the staff member can see, and the month is locked.',
            style: const TextStyle(color: AppTheme.textSecondary)),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: AppTheme.danger)),
        if (_owes) const Text('The staff member owes the shop this month, so there is nothing to pay.', style: TextStyle(color: AppTheme.danger)),
        if (!_owes && !_loading) ...[
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            initialValue: _from,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Paid from (money book) *', border: OutlineInputBorder()),
            items: [
              ..._pots.map((p) => DropdownMenuItem(value: 'P${Fmt.toInt(p['mp_id'])}', child: Text(_potLabel(p), overflow: TextOverflow.ellipsis))),
              ...widget.banks.map((b) => DropdownMenuItem(value: 'B${b.id}', child: Text('Bank: ${b.name}', overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (v) => setState(() => _from = v),
          ),
          const SizedBox(height: 10),
          if (_byNotes)
            OutlinedButton.icon(
              onPressed: _count,
              icon: const Icon(Icons.payments_outlined),
              label: Text(_denoms == null ? 'Enter the notes paid *' : notesLine(_denoms), textAlign: TextAlign.center),
            )
          else if (_from != null)
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount paid *', border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
          if (_from != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Paid ${Fmt.money(_paidAmount)}'
                '${extra > 0 ? ' · extra ${Fmt.money(extra)} — incentive or bonus' : extra < 0 ? ' · ${Fmt.money(-extra)} still to pay' : ''}',
                style: TextStyle(fontWeight: FontWeight.w700, color: extra < 0 ? AppTheme.danger : AppTheme.success),
              ),
            ),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.event_rounded),
          label: Text('Paid on ${Fmt.day(_paid)}'),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: _paid, firstDate: DateTime(2020), lastDate: DateTime.now());
            if (d != null && mounted) setState(() => _paid = d);
          },
        ),
        const SizedBox(height: 10),
        TextField(controller: _remarks, decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder())),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: ready && !_loading ? _submit : null,
          icon: const Icon(Icons.send_rounded),
          label: const Text('Release salary'),
        ),
      ]),
    );
  }
}
