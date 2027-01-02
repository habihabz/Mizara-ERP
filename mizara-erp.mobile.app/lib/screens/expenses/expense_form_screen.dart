import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/purchase_provider.dart';

/// New / edit shop expense. Same rules as the web Expenses page; the server (createOrUpdateExpense) has the final say.
class ExpenseFormScreen extends StatefulWidget {
  final int expenseId;
  final DateTime? date; // day of a new expense (Daily Cash: the day shown); null = today
  const ExpenseFormScreen({super.key, this.expenseId = 0, this.date});

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  ExpenseEntry _e = ExpenseEntry();
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  List<Map<String, dynamic>> _pots = []; // money book pots of the shop (change, petty cash, savings, owner)

  bool get _isNew => widget.expenseId == 0;
  bool get _readOnly => _e.isPurchase;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final lookups = context.read<PurchaseProvider>();
    final expenses = context.read<ExpenseProvider>();
    await lookups.loadLookups();
    if (_isNew) {
      _e = ExpenseEntry(date: widget.date, shopId: lookups.shops.length == 1 ? lookups.shops.first.id : 0);
    } else {
      final e = await expenses.fetch(widget.expenseId);
      if (e == null) {
        _loadError = 'Could not load this expense.';
      } else {
        _e = e;
      }
    }
    if (mounted) setState(() => _loading = false);
    _loadPots();
  }

  /// Pots a cash expense can be paid from. Older servers have no money book: the choice is then hidden.
  Future<void> _loadPots() async {
    if (_e.shopId == 0) return;
    try {
      final res = await ApiService.post(ApiConstants.moneyPotsEndpoint, body: {'shop': _e.shopId});
      if (res.statusCode != 200 || !mounted) return;
      final list = (jsonDecode(res.body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
      setState(() {
        _pots = list.where((p) => Fmt.toInt(p['mp_shop']) == _e.shopId && p['mp_type'] != 'Cash' && p['mp_type'] != 'Bank').toList();
        _e.sendPot = true;
        if (_e.pot != null && !_pots.any((p) => Fmt.toInt(p['mp_id']) == _e.pot)) _e.pot = null;
      });
    } catch (_) {}
  }

  String? _problem() {
    if (_e.shopId == 0) return 'Please select a shop';
    if (_e.category == null) return 'Please select a category';
    if (_e.description.trim().isEmpty) return 'Please enter a description';
    if (_e.amount <= 0) return 'Amount must be greater than zero';
    if (_e.mode == 'Bank' && _e.account == null) return 'Please select the bank account the expense was paid from';
    return null;
  }

  Future<void> _save() async {
    final problem = _problem();
    if (problem != null) {
      _toast(problem, error: true);
      return;
    }
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    final res = await context.read<ExpenseProvider>().save(_e, user?.id ?? 0);
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.ok) {
      _toast(_isNew ? 'Expense added' : 'Expense updated');
      Navigator.pop(context, true);
    } else {
      _toast(res.message.isEmpty ? 'Could not save' : res.message, error: true);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this expense?'),
        content: Text('${_e.description} · ${Fmt.money(_e.amount)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppTheme.danger)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final res = await context.read<ExpenseProvider>().delete(_e.id);
    if (!mounted) return;
    if (res.ok) {
      _toast('Expense deleted');
      Navigator.pop(context, true);
    } else {
      _toast(res.message, error: true);
    }
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppTheme.danger : AppTheme.success,
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<PurchaseProvider>();
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Add Expense' : (_readOnly ? 'Expense' : 'Edit Expense')),
        actions: [
          if (!_isNew && !_readOnly && !_loading && _loadError == null)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _saving ? null : _delete,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(child: Text(_loadError!, style: const TextStyle(color: AppTheme.danger)))
              : SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_readOnly)
                        _note('This expense was paid from Purchase Money #${_e.purchaseAdvance ?? ''}. '
                            'Change it on that purchase entry.'),
                      AbsorbPointer(
                        absorbing: _readOnly,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _fields(prov),
                        ),
                      ),
                      if (!_readOnly) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox(
                                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.check_rounded),
                            label: Text(_isNew ? 'Save Expense' : 'Update Expense'),
                          ),
                        ),
                      ],
                      if (!_isNew && _e.createdBy.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('Entered by ${_e.createdBy}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                      ],
                    ],
                  ),
                ),
    );
  }

  List<Widget> _fields(PurchaseProvider prov) {
    final accounts = prov.accountsFor(_e.shopId);
    return [
      _dateField('Date *', _e.date, (d) => setState(() => _e.date = d)),
      _dropdown<int>(
        label: 'Shop *',
        value: _e.shopId == 0 ? null : _e.shopId,
        items: prov.shops.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))).toList(),
        onChanged: (v) => setState(() {
          _e.shopId = v ?? 0;
          _e.pot = null;
          _pots = [];
          _loadPots();
          if (_e.account != null && !prov.accountsFor(_e.shopId).any((a) => a.id == _e.account)) {
            _e.account = null;
          }
        }),
      ),
      _dropdown<int>(
        label: 'Category *',
        value: _e.category,
        items: [
          // keep an inactive category visible when editing an old expense
          if (_e.category != null && !prov.categories.any((c) => c.id == _e.category))
            DropdownMenuItem(value: _e.category, child: Text(_e.categoryName)),
          ...prov.categories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))),
        ],
        onChanged: (v) => setState(() => _e.category = v),
      ),
      _text('Description *', _e.description, (v) => _e.description = v, max: 500),
      _text('Paid to', _e.paidTo, (v) => _e.paidTo = v, hint: 'Vendor / person', max: 200),
      _amount(),
      if (_readOnly)
        _text('Paid from', 'Purchase Money', (_) {})
      else ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Cash', label: Text('Cash'), icon: Icon(Icons.payments_outlined)),
              ButtonSegment(value: 'Bank', label: Text('Bank'), icon: Icon(Icons.account_balance_outlined)),
            ],
            selected: {_e.mode},
            onSelectionChanged: (s) => setState(() => _e.mode = s.first),
          ),
        ),
        if (_e.mode == 'Cash' && _pots.isNotEmpty)
          _dropdown<int?>(
            key: ValueKey('pot-${_e.shopId}-${_pots.length}'),
            label: 'Paid from',
            value: _e.pot,
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Cash box (till)')),
              ..._pots.map((p) => DropdownMenuItem<int?>(
                  value: Fmt.toInt(p['mp_id']),
                  child: Text(p['mp_type'] == 'Owner' ? 'My own money (shop owes me)' : Fmt.str(p['mp_name'])))),
            ],
            onChanged: (v) => setState(() => _e.pot = v),
          ),
        if (_e.mode == 'Bank')
          _dropdown<int>(
            key: ValueKey('acct-${_e.shopId}'),
            label: 'Bank account *',
            value: _e.account,
            items: accounts.map((a) => DropdownMenuItem(value: a.id, child: Text(a.name))).toList(),
            onChanged: (v) => setState(() => _e.account = v),
          ),
      ],
      _text(_e.mode == 'Bank' ? 'UTR / Cheque / Ref No' : 'Bill / Voucher No', _e.reference,
          (v) => _e.reference = v,
          max: 100, key: ValueKey('ref-${_e.mode}')),
      _text('Remarks', _e.remarks, (v) => _e.remarks = v, lines: 2, max: 500),
    ];
  }

  Widget _note(String text) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: AppTheme.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  Widget _text(String label, String value, ValueChanged<String> onChanged,
          {String? hint, int lines = 1, int? max, Key? key}) =>
      Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value,
          maxLines: lines,
          maxLength: max,
          textCapitalization: TextCapitalization.sentences,
          decoration: _dec(label, hint: hint),
          onChanged: onChanged,
        ),
      );

  Widget _amount() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: _e.amount == 0
              ? ''
              : _e.amount.toStringAsFixed(_e.amount == _e.amount.roundToDouble() ? 0 : 2),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
          decoration: _dec('Amount *').copyWith(prefixText: '₹ '),
          onChanged: (v) => _e.amount = double.tryParse(v) ?? 0,
        ),
      );

  Widget _dropdown<T>({
    Key? key,
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<T>(
          initialValue: items.any((i) => i.value == value) ? value : null,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
          decoration: _dec(label),
        ),
      );

  Widget _dateField(String label, DateTime value, ValueChanged<DateTime> onPicked) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: value,
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 1)),
            );
            if (d != null) onPicked(d);
          },
          child: InputDecorator(
            decoration: _dec(label).copyWith(suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18)),
            child: Text(Fmt.day(value)),
          ),
        ),
      );
}
