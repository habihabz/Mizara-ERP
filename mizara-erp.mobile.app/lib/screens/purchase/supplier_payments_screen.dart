import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/api_service.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import 'supplier_payment_form_screen.dart';
import 'supplier_payment_history_screen.dart';

/// Lower-case letters and digits only, so "A ONE FANCY, TIRUR" and "A One Fancy Tirur" match.
String _key(Object? name) => '${name ?? ''}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Letters to change to turn a into b (edit distance), stopping early above max.
int _distance(String a, String b, [int max = 3]) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final sub = prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, sub].reduce((x, y) => x < y ? x : y);
    }
    if (cur.reduce((x, y) => x < y ? x : y) > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

String _m(double v) => v < 0 ? '−${Fmt.money(-v, compact: true)}' : Fmt.money(v, compact: true);

class SupplierBalance {
  SupplierBalance(this.id, this.name, {required this.inQbizo});
  final int id;
  final String name;
  final bool inQbizo;
  double opening = 0, billed = 0, returned = 0, paid = 0, qbizoBalance = 0, erpPaid = 0, erpPosted = 0;
  int bills = 0;
  String lastBill = '', lastPaid = '';
  double get balance => inQbizo ? qbizoBalance - erpPaid : billed - erpPaid;
}

class SupplierPaymentLine {
  SupplierPaymentLine(this.date, this.supplier, this.source, this.ref, this.note, this.amount, {this.bill = 0, this.counted = true, this.entry});
  final String date, supplier, source, ref, note;
  final double amount, bill;
  final bool counted;
  final Map<String, dynamic>? entry; // a payment entered in the ERP (dbo.SupplierPayments): editable
}

/// Supplier Payments (same as the web Offline ERP > Supplier Payments): Qbizo report "supplierPayments" (each supplier
/// account: opening, billed, returned, paid, balance) merged by supplier name with the ERP purchase-money bills
/// (SupplierPayment/getAdvancePayments): same name, else a Qbizo bill of the same amount (±₹1) within 7 days, else the one
/// supplier whose name starts with the other or is spelt at most 2 letters differently. A Qbizo supplier: ERP paid is taken off its Qbizo balance; a supplier only in the
/// ERP: balance = bill − paid; purchase money already posted in Qbizo is listed but not counted again. A supplier opens
/// the statement. Payments are entered here too ("Pay" / "Add payment", SupplierPaymentFormScreen); entered payments
/// come straight off the chosen Qbizo supplier until marked posted. Opened from the Purchase Dashboard and Cash & Bank (keys `purchase_dash`, `cash_bank`).
class SupplierPaymentsScreen extends StatefulWidget {
  const SupplierPaymentsScreen({super.key});

  @override
  State<SupplierPaymentsScreen> createState() => _SupplierPaymentsScreenState();
}

class _SupplierPaymentsScreenState extends State<SupplierPaymentsScreen> {
  static final DateTime _start = DateTime(2026, 10, 1);
  DateTime _from = _start;
  DateTime _to = DateTime.now();
  bool _loading = true;
  bool _owedOnly = false;
  bool _showPayments = false;
  String _search = '';
  String? _error;
  String? _erpNote;
  List<SupplierBalance> _all = [];
  List<SupplierPaymentLine> _payments = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<dynamic>> _entries() async {
    try {
      final r = await ApiService.post('/api/SupplierPayment/getPayments',
          body: {'shop': 0, 'status': '', 'from_date': Fmt.apiDate(_from), 'to_date': Fmt.apiDate(_to)});
      if (r.statusCode == 200) return jsonDecode(r.body) as List<dynamic>;
    } catch (_) {}
    _erpNote = 'Payments entered in the ERP could not be loaded: Qbizo only.';
    return [];
  }

  Future<List<dynamic>> _erp() async {
    _erpNote = null;
    try {
      final r = await ApiService.post('/api/SupplierPayment/getAdvancePayments',
          body: {'shop': 0, 'status': '', 'from_date': Fmt.apiDate(_from), 'to_date': Fmt.apiDate(_to)});
      if (r.statusCode == 200) return jsonDecode(r.body) as List<dynamic>;
    } catch (_) {}
    _erpNote = 'Purchase money payments (ERP) could not be loaded: Qbizo only.';
    return [];
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Future.wait([
        QbizoApi.report('supplierPayments', {'from': Fmt.apiDate(_from), 'to': Fmt.apiDate(_to)}),
        _erp(),
        _entries(),
      ]);
      final sets = res[0] as List<List<QbizoRow>>;
      final erp = res[1];
      final byKey = <String, SupplierBalance>{};
      final all = <SupplierBalance>[];
      for (final s in sets.isNotEmpty ? sets[0] : <QbizoRow>[]) {
        final x = SupplierBalance(Fmt.toInt(s['supplier_id']), Fmt.str(s['supplier']), inQbizo: true)
          ..opening = Fmt.toDouble(s['opening'])
          ..billed = Fmt.toDouble(s['billed'])
          ..returned = Fmt.toDouble(s['returned'])
          ..paid = Fmt.toDouble(s['paid'])
          ..qbizoBalance = Fmt.toDouble(s['balance'])
          ..bills = Fmt.toInt(s['bills'])
          ..lastBill = Fmt.str(s['last_bill'])
          ..lastPaid = Fmt.str(s['last_paid']);
        byKey[_key(x.name)] = x;
        all.add(x);
      }
      final pays = <SupplierPaymentLine>[
        for (final p in sets.length > 1 ? sets[1] : <QbizoRow>[])
          SupplierPaymentLine(Fmt.str(p['date']), Fmt.str(p['supplier']), 'Qbizo', '${Fmt.str(p['voucher'])} ${Fmt.str(p['voucher_no'])}'.trim(),
              Fmt.str(p['narration']), Fmt.toDouble(p['amount'])),
      ];
      final qRows = [...all];
      final qBills = [
        for (final q in sets.length > 2 ? sets[2] : <QbizoRow>[])
          {'id': Fmt.toInt(q['supplier_id']), 'd': Fmt.date(q['date']), 'amount': Fmt.toDouble(q['amount']), 'used': false},
      ];
      for (final b in erp) {
        final name = Fmt.str(b['supplier']).trim().isEmpty ? 'Supplier not named' : Fmt.str(b['supplier']).trim();
        final key = _key(name);
        var x = byKey[key];
        var how = '';
        final billAmt = Fmt.toDouble(b['bill_amount']);
        final bd = Fmt.date(b['date']);
        if (x == null && billAmt > 0 && bd != null) {
          final hits = qBills.where((q) {
            final d = q['d'] as DateTime?;
            return q['used'] != true && d != null && ((q['amount'] as double) - billAmt).abs() < 1 && d.difference(bd).inDays.abs() <= 7;
          }).toList();
          final ids = hits.map((q) => q['id']).toSet();
          if (ids.length == 1) {
            hits.sort((a, c) => (a['d'] as DateTime).difference(bd).inDays.abs().compareTo((c['d'] as DateTime).difference(bd).inDays.abs()));
            hits.first['used'] = true;
            for (final r in qRows) {
              if (r.id == ids.first) x = r;
            }
            if (x != null) how = 'matched by bill amount';
          }
        }
        if (x == null && key.length >= 5) {
          final like = qRows.where((r) => _key(r.name).startsWith(key) || key.startsWith(_key(r.name))).toList();
          if (like.length == 1) {
            x = like.first;
            how = 'matched by name';
          }
        }
        if (x == null && key.length >= 6) {
          final near = qRows.where((r) => _distance(key, _key(r.name), 2) <= 2).toList();
          if (near.length == 1) {
            x = near.first;
            how = 'matched by name';
          }
        }
        if (x == null) {
          x = SupplierBalance(0, name, inQbizo: false);
          all.add(x);
        }
        byKey[key] = x;
        final posted = Fmt.str(b['posted_yn']) == 'Y';
        final paid = Fmt.toDouble(b['paid_amount']), bill = Fmt.toDouble(b['bill_amount']);
        final date = Fmt.str(b['date']);
        if (posted) {
          x.erpPosted += paid;
        } else {
          x.erpPaid += paid;
          if (!x.inQbizo) {
            x.billed += bill;
            x.bills++;
            if (date.compareTo(x.lastBill) > 0) x.lastBill = date;
          }
        }
        if (paid > 0 && date.compareTo(x.lastPaid) > 0) x.lastPaid = date;
        pays.add(SupplierPaymentLine(date, x.name, 'Purchase money', 'Bill ${Fmt.str(b['bill_no']).isEmpty ? '-' : Fmt.str(b['bill_no'])} · #${Fmt.str(b['advance_id'])}',
            [if (how.isNotEmpty) '"$name" $how', Fmt.str(b['person']), if (posted) 'posted in Qbizo, not counted again'].where((s) => s.isNotEmpty).join(' · '), paid,
            bill: bill, counted: !posted));
      }
      for (final e in res[2]) {
        final m = Map<String, dynamic>.from(e as Map);
        final name = Fmt.str(m['spm_supplier_name']).trim();
        final sid = Fmt.toInt(m['spm_supplier_id']);
        SupplierBalance? x;
        if (sid > 0) {
          for (final r in qRows) {
            if (r.id == sid) x = r;
          }
        }
        x ??= byKey[_key(name)];
        if (x == null) {
          x = SupplierBalance(0, name, inQbizo: false);
          all.add(x);
          byKey[_key(name)] = x;
        }
        final posted = Fmt.str(m['spm_posted_yn']) == 'Y';
        final amount = Fmt.toDouble(m['spm_amount']);
        final date = Fmt.str(m['spm_date']);
        if (posted) {
          x.erpPosted += amount;
        } else {
          x.erpPaid += amount;
        }
        if (date.compareTo(x.lastPaid) > 0) x.lastPaid = date;
        final bank = Fmt.str(m['spm_payment_mode']) == 'Bank';
        pays.add(SupplierPaymentLine(date, x.name, 'Payment',
            [bank ? (Fmt.str(m['account_name']).isEmpty ? 'Bank' : Fmt.str(m['account_name'])) : 'Cash', Fmt.str(m['spm_reference'])]
                .where((t) => t.isNotEmpty).join(' · '),
            [Fmt.str(m['spm_remarks']), if (posted) 'posted in Qbizo, not counted again'].where((t) => t.isNotEmpty).join(' · '), amount,
            counted: !posted, entry: m));
      }
      all.sort((a, b) {
        final c = b.balance.compareTo(a.balance);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
      pays.sort((a, b) => b.date.compareTo(a.date));
      _all = all;
      _payments = pays;
    } on QbizoNoAccess {
      _error = 'Your role cannot read supplier accounts (needs the Purchase Dashboard or Cash & Bank screen).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _from, end: _to),
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime.now(),
      helpText: 'Supplier payments period',
    );
    if (r == null) return;
    _from = r.start;
    _to = r.end;
    await _load();
  }

  List<SupplierBalance> get _rows {
    final q = _key(_search);
    return _all.where((s) => (q.isEmpty || _key(s.name).contains(q)) && (!_owedOnly || s.balance.abs() >= 1)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    double sum(double Function(SupplierBalance) f) => rows.fold(0.0, (t, s) => t + f(s));
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Supplier Payments'),
        actions: [
          IconButton(
            tooltip: 'Payment history',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SupplierPaymentHistoryScreen())),
          ),
          IconButton(tooltip: 'Period', icon: const Icon(Icons.date_range_rounded), onPressed: _pickRange),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      floatingActionButton: _error == null && !_loading
          ? FloatingActionButton.extended(onPressed: () => _pay(), icon: const Icon(Icons.add_rounded), label: const Text('Add payment'))
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
          children: [
            InkWell(
              onTap: _pickRange,
              child: Text('${Fmt.day(_from)} – ${Fmt.day(_to)}  (change)', style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            ),
            const SizedBox(height: 10),
            if (_loading && _all.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
              )
            else ...[
              _hero(sum((s) => s.balance), rows.where((s) => s.balance >= 1).length, rows.length),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _chip('Billed', _m(sum((s) => s.billed))),
                _chip('Returned', _m(sum((s) => s.returned))),
                _chip('Paid in Qbizo', _m(sum((s) => s.paid))),
                _chip('Paid in ERP', _m(sum((s) => s.erpPaid))),
              ]),
              if (_erpNote != null) ...[
                const SizedBox(height: 8),
                Text(_erpNote!, style: const TextStyle(fontSize: 11, color: AppTheme.warning)),
              ],
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Search supplier',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
              Row(children: [
                FilterChip(
                  label: const Text('Only still owed'),
                  selected: _owedOnly,
                  onSelected: (v) => setState(() => _owedOnly = v),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => setState(() => _showPayments = !_showPayments),
                  icon: Icon(_showPayments ? Icons.people_alt_rounded : Icons.payments_rounded, size: 18),
                  label: Text(_showPayments ? 'Suppliers' : 'Payments (${_payments.length})'),
                ),
              ]),
              const SizedBox(height: 4),
              if (_showPayments) ...[
                if (_payments.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('No supplier payments in this period, in Qbizo or in purchase money.',
                        textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
                  ),
                for (final p in _payments) _paymentTile(p),
              ] else ...[
                if (rows.isEmpty)
                  const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('No suppliers.'))),
                for (final s in rows) _supplierTile(s),
              ],
              const SizedBox(height: 10),
              const Text(
                'Balance = opening + billed − returned − paid in Qbizo − paid in the ERP (payments entered here + purchase money). '
                'Anything marked posted in Qbizo is not counted again. Tap an entered payment to edit, delete or mark it posted.',
                style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<PaySupplier> get _paySuppliers {
    final list = [for (final s in _all) if (s.inQbizo) PaySupplier(s.id, s.name, s.balance)];
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  Future<void> _pay({SupplierBalance? s, Map<String, dynamic>? entry}) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => SupplierPaymentFormScreen(
        suppliers: _paySuppliers,
        supplier: s == null ? null : PaySupplier(s.inQbizo ? s.id : 0, s.name, s.balance),
        entry: entry,
      ),
    ));
    if (saved == true) await _load();
  }

  Future<void> _entryActions(SupplierPaymentLine p) async {
    final e = p.entry!;
    final posted = Fmt.str(e['spm_posted_yn']) == 'Y';
    final user = context.read<AuthProvider>().currentUser?.id ?? 0;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('${_m(p.amount)} to ${p.supplier}'), subtitle: Text('${Fmt.day(p.date)} · ${p.ref}')),
          if (!posted) ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('Edit'), onTap: () => Navigator.pop(c, 'edit')),
          ListTile(
            leading: Icon(posted ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded),
            title: Text(posted ? 'Remove the posted mark' : 'Mark as posted in Qbizo'),
            subtitle: posted ? null : const Text('Keyed into Qbizo: the report then takes it from Qbizo'),
            onTap: () => Navigator.pop(c, 'post'),
          ),
          if (!posted)
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
              title: const Text('Delete', style: TextStyle(color: AppTheme.danger)),
              onTap: () => Navigator.pop(c, 'delete'),
            ),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _pay(entry: e);
      return;
    }
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Delete this payment?'),
          content: Text('${_m(p.amount)} to ${p.supplier} on ${Fmt.day(p.date)}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete', style: TextStyle(color: AppTheme.danger))),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      final res = action == 'delete'
          ? await ApiService.post('/api/SupplierPayment/deletePayment', body: Fmt.toInt(e['spm_id']))
          : await ApiService.post('/api/SupplierPayment/markPosted',
              body: {'id': Fmt.toInt(e['spm_id']), 'posted': posted ? 'N' : 'Y', 'voucher_no': '', 'user': user});
      final body = res.statusCode == 200 ? jsonDecode(res.body) as Map<String, dynamic> : null;
      if (!mounted) return;
      final ok = body != null && Fmt.toInt(body['id']) > 0;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(Fmt.str(body?['message']).isEmpty ? (ok ? 'Done' : 'Could not change it') : Fmt.str(body?['message'])),
        backgroundColor: ok ? AppTheme.success : AppTheme.danger,
        behavior: SnackBarBehavior.floating,
      ));
      if (ok) await _load();
    } catch (_) {}
  }

  Widget _hero(double owed, int owing, int count) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF07533D), Color(0xFF043325)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Balance owed to suppliers · ${Fmt.day(_to)}', style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(_m(owed), style: const TextStyle(color: Color(0xFFE8CF9F), fontSize: 28, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 4),
        Text('$owing of $count suppliers still owed', style: const TextStyle(color: Colors.white70, fontSize: 12)),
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

  Widget _supplierTile(SupplierBalance s) {
    final owed = s.balance >= 1;
    final paid = s.paid + s.erpPaid;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final pay = await Navigator.push<bool>(context, MaterialPageRoute(
            builder: (_) => SupplierStatementScreen(
              supplier: s,
              from: _from,
              to: _to,
              erp: _payments.where((p) => p.source != 'Qbizo' && _key(p.supplier) == _key(s.name)).toList(),
            ),
          ));
          if (pay == true) await _pay(s: s);
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name + (s.inQbizo ? '' : '  (ERP only)'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                    const SizedBox(height: 2),
                    Text(
                      'Billed ${_m(s.billed)} · ${s.bills} bills${s.returned > 0 ? ' · returned ${_m(s.returned)}' : ''}'
                      '${paid > 0 ? ' · paid ${_m(paid)}' : ''}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                    Text(
                      'Last bill ${s.lastBill.isEmpty ? '—' : Fmt.day(s.lastBill)} · last paid ${s.lastPaid.isEmpty ? '—' : Fmt.day(s.lastPaid)}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_m(s.balance), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: owed ? AppTheme.danger : AppTheme.success)),
                  Text(owed ? 'owed' : 'settled', style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 28,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12), visualDensity: VisualDensity.compact),
                      onPressed: () => _pay(s: s),
                      child: const Text('Pay', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _paymentTile(SupplierPaymentLine p) => InkWell(
    onTap: p.entry == null ? null : () => _entryActions(p),
    child: _paymentRow(p),
  );

  Widget _paymentRow(SupplierPaymentLine p) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.supplier, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.counted ? AppTheme.textPrimary : AppTheme.textMuted)),
              Text('${Fmt.day(p.date)} · ${p.source} · ${p.ref}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              if (p.note.isNotEmpty) Text(p.note, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(_m(p.amount), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.counted ? AppTheme.primary : AppTheme.textMuted)),
      ],
    ),
  );
}

/// One supplier's statement: Qbizo "supplierStatement" (opening, bills, returns, payments) plus that supplier's ERP
/// purchase-money payments, oldest first with the running amount owed.
class SupplierStatementScreen extends StatefulWidget {
  const SupplierStatementScreen({super.key, required this.supplier, required this.from, required this.to, required this.erp});
  final SupplierBalance supplier;
  final DateTime from, to;
  final List<SupplierPaymentLine> erp;

  @override
  State<SupplierStatementScreen> createState() => _SupplierStatementScreenState();
}

class _Line {
  _Line(this.date, this.entry, this.note, this.bill, this.paid, {this.muted = false});
  final String date, entry, note;
  final double bill, paid;
  final bool muted;
  double owed = 0;
}

class _SupplierStatementScreenState extends State<SupplierStatementScreen> {
  bool _loading = true;
  String? _error;
  String _phone = '';
  double _opening = 0;
  List<_Line> _lines = [];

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
    final s = widget.supplier;
    final lines = <_Line>[];
    try {
      if (s.inQbizo && s.id > 0) {
        final sets = await QbizoApi.report('supplierStatement', {'id': s.id, 'from': Fmt.apiDate(widget.from), 'to': Fmt.apiDate(widget.to)});
        final h = sets.isNotEmpty && sets[0].isNotEmpty ? sets[0].first : null;
        _opening = Fmt.toDouble(h?['opening']);
        _phone = Fmt.str(h?['phone']);
        for (final l in sets.length > 1 ? sets[1] : <QbizoRow>[]) {
          final entry = '${Fmt.str(l['voucher'])} ${Fmt.str(l['voucher_no'])}'.trim();
          final note = Fmt.str(l['narration']);
          lines.add(_Line(Fmt.str(l['date']), entry, note == '${Fmt.str(l['voucher'])}:${Fmt.str(l['voucher_no'])}' ? '' : note,
              Fmt.toDouble(l['credit']), Fmt.toDouble(l['debit'])));
        }
        for (final p in widget.erp) {
          lines.add(_Line(p.date, '${p.source == 'Payment' ? 'Payment' : 'Purchase money'} · ${p.ref}', p.note, 0, p.counted ? p.amount : 0, muted: !p.counted));
        }
      } else {
        _opening = 0;
        for (final p in widget.erp.where((p) => p.counted)) {
          if (p.source == 'Payment') {
            lines.add(_Line(p.date, 'Payment · ${p.ref}', p.note, 0, p.amount));
          } else {
            lines.add(_Line(p.date, 'Purchase money bill · ${p.ref}', 'Bill', p.bill, 0));
            lines.add(_Line(p.date, 'Paid from purchase money', p.note, 0, p.amount));
          }
        }
        for (final p in widget.erp.where((p) => !p.counted)) {
          lines.add(_Line(p.date, '${p.source == 'Payment' ? 'Payment' : 'Purchase money'} · ${p.ref}', p.note, 0, 0, muted: true));
        }
      }
      lines.sort((a, b) => a.date.compareTo(b.date));
      var owed = _opening;
      for (final l in lines) {
        owed += l.bill - l.paid;
        l.owed = owed;
      }
      _lines = lines;
    } on QbizoNoAccess {
      _error = 'Your role cannot read supplier accounts.';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final closing = _lines.isEmpty ? _opening : _lines.last.owed;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(widget.supplier.name, overflow: TextOverflow.ellipsis)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.pop(context, true),
        icon: const Icon(Icons.payments_rounded),
        label: const Text('Pay'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Text('Statement ${Fmt.day(widget.from)} – ${Fmt.day(widget.to)}${_phone.isEmpty ? '' : ' · $_phone'}',
                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)))
            else
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
                child: Column(
                  children: [
                    _row('Opening balance', '', _m(_opening), bold: true),
                    if (_lines.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('No entries in this period.', style: TextStyle(color: AppTheme.textSecondary))),
                    for (final l in _lines) _lineTile(l),
                    _row('Owed at ${Fmt.day(widget.to)}', '', _m(closing), bold: true, big: true),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _lineTile(_Line l) {
    final c = l.muted ? AppTheme.textMuted : AppTheme.textPrimary;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.entry, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c)),
                Text([Fmt.day(l.date), if (l.note.isNotEmpty) l.note].join(' · '), style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (l.bill > 0) Text('+${_m(l.bill)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: l.muted ? c : AppTheme.danger)),
              if (l.paid > 0) Text('−${_m(l.paid)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: l.muted ? c : AppTheme.success)),
              if (l.bill == 0 && l.paid == 0) Text('posted', style: TextStyle(fontSize: 11, color: c)),
              Text('owed ${_m(l.owed)}', style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String sub, String value, {bool bold = false, bool big = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: TextStyle(fontSize: big ? 14 : 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w500))),
        Text(value, style: TextStyle(fontSize: big ? 15 : 13, fontWeight: FontWeight.w800, color: AppTheme.primary)),
      ],
    ),
  );
}
