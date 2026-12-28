import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/purchase_provider.dart';

/// A supplier the payment can go to: Qbizo supplier account (id > 0) or a name only, with what is owed now.
class PaySupplier {
  const PaySupplier(this.id, this.name, this.owed);
  final int id;
  final String name;
  final double owed;
}

/// New / edit payment to a supplier (POST /api/SupplierPayment/createOrUpdatePayment → dbo.SupplierPayments). Cash comes
/// out of the shop cash box (Daily Cash), Bank out of the chosen account. Same rules as the web Supplier Payments page;
/// the server has the final say. Pops `true` when saved.
class SupplierPaymentFormScreen extends StatefulWidget {
  const SupplierPaymentFormScreen({super.key, required this.suppliers, this.supplier, this.entry});
  final List<PaySupplier> suppliers;
  final PaySupplier? supplier;
  final Map<String, dynamic>? entry; // getPayments row when editing

  @override
  State<SupplierPaymentFormScreen> createState() => _SupplierPaymentFormScreenState();
}

class _SupplierPaymentFormScreenState extends State<SupplierPaymentFormScreen> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _remarks = TextEditingController();
  int _id = 0;
  int _supplierId = 0;
  String _supplierName = '';
  int _shop = 0;
  DateTime _date = DateTime.now();
  String _mode = 'Cash';
  int? _account;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    if (e != null) {
      _id = Fmt.toInt(e['spm_id']);
      _supplierId = Fmt.toInt(e['spm_supplier_id']);
      _supplierName = Fmt.str(e['spm_supplier_name']);
      _shop = Fmt.toInt(e['spm_shop']);
      _date = Fmt.date(e['spm_date']) ?? DateTime.now();
      _amount.text = Fmt.toDouble(e['spm_amount']).toStringAsFixed(2).replaceAll(RegExp(r'\.00$'), '');
      _mode = Fmt.str(e['spm_payment_mode']) == 'Bank' ? 'Bank' : 'Cash';
      _account = Fmt.toInt(e['spm_account']) > 0 ? Fmt.toInt(e['spm_account']) : null;
      _reference.text = Fmt.str(e['spm_reference']);
      _remarks.text = Fmt.str(e['spm_remarks']);
    } else if (widget.supplier != null) {
      _supplierId = widget.supplier!.id;
      _supplierName = widget.supplier!.name;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final lookups = context.read<PurchaseProvider>();
    await lookups.loadLookups();
    if (_shop == 0 && lookups.shops.length == 1) _shop = lookups.shops.first.id;
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _remarks.dispose();
    super.dispose();
  }

  PaySupplier? get _picked {
    for (final s in widget.suppliers) {
      if (_supplierId > 0 && s.id == _supplierId) return s;
    }
    return null;
  }

  String? _check() {
    if (_supplierId == 0 && _supplierName.trim().isEmpty) return 'Please select the supplier';
    if (_shop == 0) return 'Please select the shop';
    if ((double.tryParse(_amount.text.trim()) ?? 0) <= 0) return 'Amount must be greater than zero';
    if (_mode == 'Bank' && (_account ?? 0) == 0) return 'Please select the bank account';
    return null;
  }

  Future<void> _save() async {
    final err = _check();
    if (err != null) {
      _snack(err, error: true);
      return;
    }
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    try {
      final res = await ApiService.post('/api/SupplierPayment/createOrUpdatePayment', body: {
        'spm_id': _id,
        'spm_date': Fmt.apiDate(_date),
        'spm_shop': _shop,
        'spm_supplier_id': _supplierId > 0 ? _supplierId : null,
        'spm_supplier_name': _supplierName.trim(),
        'spm_amount': double.parse(_amount.text.trim()),
        'spm_payment_mode': _mode,
        'spm_account': _mode == 'Bank' ? _account : null,
        'spm_reference': _reference.text.trim(),
        'spm_remarks': _remarks.text.trim(),
        'user': user?.id ?? 0,
      });
      final body = res.statusCode == 200 ? jsonDecode(res.body) as Map<String, dynamic> : null;
      if (body != null && Fmt.toInt(body['id']) > 0) {
        if (!mounted) return;
        _snack(Fmt.str(body['message']).isEmpty ? 'Payment saved' : Fmt.str(body['message']));
        Navigator.pop(context, true);
        return;
      }
      _snack(res.statusCode == 403 ? 'Your role cannot enter supplier payments.' : Fmt.str(body?['message']).isEmpty ? 'Could not save the payment' : Fmt.str(body?['message']),
          error: true);
    } catch (_) {
      _snack('Could not reach the server', error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  void _snack(String m, {bool error = false}) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(m),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
        behavior: SnackBarBehavior.floating,
      ));

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<PurchaseProvider>();
    final accounts = prov.accountsFor(_shop);
    final picked = _picked;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(_id > 0 ? 'Edit payment' : 'Pay supplier')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                if (_supplierId > 0 || _supplierName.isEmpty)
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _supplierId > 0 ? _supplierId : null,
                    decoration: const InputDecoration(labelText: 'Supplier', border: OutlineInputBorder()),
                    items: [for (final s in widget.suppliers) DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => setState(() {
                      _supplierId = v ?? 0;
                      _supplierName = _picked?.name ?? '';
                    }),
                  )
                else
                  TextFormField(
                    initialValue: _supplierName,
                    decoration: const InputDecoration(labelText: 'Supplier', border: OutlineInputBorder()),
                    onChanged: (v) => _supplierName = v,
                  ),
                if (picked != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text('Owed now: ${Fmt.money(picked.owed, compact: true)}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: picked.owed >= 1 ? AppTheme.danger : AppTheme.success)),
                  ),
                const SizedBox(height: 14),
                if (prov.shops.length > 1) ...[
                  DropdownButtonFormField<int>(
                    initialValue: _shop == 0 ? null : _shop,
                    decoration: const InputDecoration(labelText: 'Shop', border: OutlineInputBorder()),
                    items: prov.shops.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))).toList(),
                    onChanged: (v) => setState(() {
                      _shop = v ?? 0;
                      if (_account != null && !prov.accountsFor(_shop).any((a) => a.id == _account)) _account = null;
                    }),
                  ),
                  const SizedBox(height: 14),
                ],
                Row(children: [
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2025, 1, 1), lastDate: DateTime.now());
                        if (d != null) setState(() => _date = d);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'Date', border: OutlineInputBorder()),
                        child: Text(Fmt.day(_date)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Amount (₹)', border: OutlineInputBorder()),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'Cash', label: Text('Cash'), icon: Icon(Icons.payments_outlined)),
                    ButtonSegment(value: 'Bank', label: Text('Bank'), icon: Icon(Icons.account_balance_outlined)),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (v) => setState(() => _mode = v.first),
                ),
                if (_mode == 'Bank') ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<int>(
                    key: ValueKey('acct-$_shop'),
                    isExpanded: true,
                    initialValue: accounts.any((a) => a.id == _account) ? _account : null,
                    decoration: const InputDecoration(labelText: 'Bank account', border: OutlineInputBorder()),
                    items: accounts.map((a) => DropdownMenuItem(value: a.id, child: Text(a.name))).toList(),
                    onChanged: (v) => setState(() => _account = v),
                  ),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _reference,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Reference (cheque / UPI / UTR no.)', border: OutlineInputBorder()),
                ),
                TextField(
                  controller: _remarks,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder()),
                ),
                const Text('Cash comes out of the shop cash box (Daily Cash); bank payments show in that account\'s ledger.',
                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.save_rounded),
                  label: const Text('Save payment'),
                ),
              ],
            ),
    );
  }
}
