import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/purchase_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/purchase_provider.dart';

/// New / edit purchase entry. Rules match the web "Purchase Money" page:
/// money taken (cash / bank) → supplier bills paid + trip expenses → settle with the balance returned.
class PurchaseFormScreen extends StatefulWidget {
  final int entryId;
  const PurchaseFormScreen({super.key, this.entryId = 0});

  @override
  State<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends State<PurchaseFormScreen> {
  PurchaseEntry _p = PurchaseEntry();
  List<PurchaseBill> _bills = [];
  List<TripExpense> _trip = [];
  bool _settle = false;
  int _settleGen = 0; // rebuilds the returned-amount fields when settling pre-fills them
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  String? _loadError;

  bool get _isNew => widget.entryId == 0;
  bool get _readOnly => _p.isPosted;

  double get _spent => _bills.fold(0.0, (s, b) => s + b.paidAmount) + _trip.fold(0.0, (s, e) => s + e.amount);
  double get _balance => _p.totalTaken - _spent;
  double get _unallocated => _round(_balance - _p.cashReturned - _p.bankReturned);
  static double _round(double v) => (v * 100).roundToDouble() / 100;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final prov = context.read<PurchaseProvider>();
    await prov.loadLookups();
    if (_isNew) {
      _p = PurchaseEntry(shopId: prov.shops.length == 1 ? prov.shops.first.id : 0);
    } else {
      final r = await prov.fetch(widget.entryId);
      if (r == null) {
        _loadError = 'Could not load this purchase entry.';
      } else {
        _p = r.$1;
        _bills = r.$2;
        _trip = r.$3;
        _settle = _p.isSettled;
      }
    }
    _openedSuppliers = _bills.map((b) => PurchaseProvider.supplierKey(b.supplierName)).where((k) => k.isNotEmpty).toSet();
    if (mounted) setState(() => _loading = false);
    _loadPots();
    if (prov.qbizoSuppliers == null) prov.loadQbizoSuppliers(); // try again each time: the network may be back
  }

  /// Supplier names already on the entry when it was opened (kept even if they are not Qbizo suppliers).
  Set<String> _openedSuppliers = {};

  /// The bill's supplier must be a Qbizo supplier when Qbizo can be reached.
  bool _notInQbizo(PurchaseBill b) {
    final prov = context.read<PurchaseProvider>();
    return prov.qbizoSuppliers != null && b.supplierName.trim().isNotEmpty && prov.qbizoName(b.supplierName) == null
        && !_openedSuppliers.contains(PurchaseProvider.supplierKey(b.supplierName));
  }

  // Money book pots of every shop: where the cash comes from / goes back to. Older servers: choice hidden.
  List<Map<String, dynamic>> _pots = [];

  Future<void> _loadPots() async {
    try {
      final res = await ApiService.post(ApiConstants.moneyPotsEndpoint, body: {'shop': 0});
      if (res.statusCode != 200 || !mounted) return;
      final list = (jsonDecode(res.body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
      setState(() {
        _pots = list;
        if (_isNew && _p.pot == null) _p.pot = _savingsPot;
      });
    } catch (_) {}
  }

  /// Purchase cash is taken from the shop's Savings box by default.
  int? get _savingsPot =>
      _pots.where((p) => Fmt.toInt(p['mp_shop']) == _p.shopId && p['mp_type'] == 'Savings' && p['mp_active_yn'] != 'N').map((p) => Fmt.toInt(p['mp_id'])).firstOrNull;

  /// Change, petty cash, savings box and owner's money of the shop (the cash box is the default).
  List<Map<String, dynamic>> get _otherPots => _pots
      .where((p) => Fmt.toInt(p['mp_shop']) == _p.shopId && p['mp_type'] != 'Cash' && p['mp_type'] != 'Bank')
      .toList();
  int? get _cashBoxPot =>
      _pots.where((p) => Fmt.toInt(p['mp_shop']) == _p.shopId && p['mp_type'] == 'Cash').map((p) => Fmt.toInt(p['mp_id'])).firstOrNull;

  String _potName(Map<String, dynamic> p, {bool back = false}) => p['mp_type'] == 'Owner'
      ? (back ? 'Back to owner' : 'My own money (owner)')
      : '${Fmt.str(p['mp_name'])}  (${Fmt.money(p['mp_balance'], compact: true)})';

  /// Pots extra money can come from: every cash pot of the shop (owner's money too) except the main one.
  List<Map<String, dynamic>> get _extraPots {
    final main = _p.pot ?? _cashBoxPot;
    return _pots
        .where((p) => Fmt.toInt(p['mp_shop']) == _p.shopId && p['mp_type'] != 'Bank' && Fmt.toInt(p['mp_id']) != main)
        .toList();
  }

  Widget _extraRow(PotExtra x) => Padding(
        key: ObjectKey(x),
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<int?>(
              initialValue: _extraPots.any((p) => Fmt.toInt(p['mp_id']) == x.pot) ? x.pot : null,
              isExpanded: true,
              decoration: _dec('Extra from'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('Choose pot…')),
                ..._extraPots.map((p) => DropdownMenuItem<int?>(
                    value: Fmt.toInt(p['mp_id']),
                    child: Text(p['mp_type'] == 'Cash' ? 'Cash box  (${Fmt.money(p['mp_balance'], compact: true)})' : _potName(p), overflow: TextOverflow.ellipsis))),
              ],
              onChanged: _readOnly ? null : (v) => setState(() => x.pot = v),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextFormField(
              initialValue: x.amount == 0 ? '' : x.amount.toStringAsFixed(x.amount == x.amount.roundToDouble() ? 0 : 2),
              readOnly: _readOnly,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
              decoration: _dec('Amount').copyWith(prefixText: '₹ '),
              onChanged: (v) => setState(() {
                final main = _p.mainCash;
                x.amount = double.tryParse(v) ?? 0;
                _p.cashTaken = ((main + _p.extraTotal) * 100).round() / 100;
              }),
            ),
          ),
          if (!_readOnly)
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close, color: AppTheme.danger),
              onPressed: () => setState(() {
                final main = _p.mainCash;
                _p.extras.remove(x);
                _p.cashTaken = ((main + _p.extraTotal) * 100).round() / 100;
              }),
            ),
        ]),
      );

  Widget _potDropdown(String label, int value, List<DropdownMenuItem<int>> items, ValueChanged<int?> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<int>(
          key: ValueKey('$label-${_p.shopId}-${_pots.length}-${_p.pot}'),
          initialValue: items.any((i) => i.value == value) ? value : 0,
          isExpanded: true,
          items: items,
          onChanged: _readOnly ? null : onChanged,
          decoration: _dec(label),
        ),
      );

  // ─── validation (same messages as the web page) ───
  // ─── Count by notes: notes taken out of the main pot / balance notes put back at settle ──
  int _notesGen = 0; // bumps the amount fields after a count sets them
  static const _cashTypes = ['Cash', 'Change', 'Petty', 'Savings'];
  bool _isCashPot(int? id) => id != null && _pots.any((p) => Fmt.toInt(p['mp_id']) == id && _cashTypes.contains(p['mp_type']));
  int? get _takePot => _p.pot ?? _cashBoxPot;
  int? get _retPot => _p.returnPot ?? _p.pot ?? _cashBoxPot;
  String _potLabel(int? id) => Fmt.str(_pots.where((p) => Fmt.toInt(p['mp_id']) == id).firstOrNull?['mp_name']);

  Future<void> _countNotes(bool take) async {
    Map<String, int> have = {};
    if (take) {
      try {
        final res = await ApiService.post(ApiConstants.moneyNotesEndpoint, body: {'shop': _p.shopId});
        if (res.statusCode == 200) {
          final j = jsonDecode(res.body);
          for (final r in (j['rows'] as List? ?? const [])) {
            if (Fmt.toInt(r['mp_id']) != _takePot) continue;
            have['${r['t']}${Fmt.toDouble(r['d']).round()}'] = Fmt.toInt(r['c']);
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final json = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => PurchaseNotesSheet(
        title: take ? 'Notes out of ${_potLabel(_takePot)}' : 'Notes into ${_potLabel(_retPot)}',
        initial: take ? _p.takeDenoms : _p.returnDenoms,
        have: take ? have : const {},
      ),
    );
    if (json == null || !mounted) return;
    setState(() {
      final v = json.isEmpty ? null : json;
      final total = notesTotal(v);
      if (take) {
        _p.takeDenoms = v;
        if (v != null) _p.cashTaken = ((total + _p.extraTotal) * 100).round() / 100;
      } else {
        _p.returnDenoms = v;
        if (v != null) _p.cashReturned = total;
      }
      _notesGen++;
    });
  }

  Widget _notesRow(bool take) {
    final json = take ? _p.takeDenoms : _p.returnDenoms;
    final amount = take ? _p.mainCash : _p.cashReturned;
    final has = notesTotal(json) > 0;
    final off = has && notesTotal(json) != amount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        const Icon(Icons.payments_outlined, size: 18, color: AppTheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: has
              ? Text(notesLine(json) + (off ? '  ·  ${Fmt.money(notesTotal(json))} ≠ ${Fmt.money(amount)}' : ''),
                  style: TextStyle(fontSize: 12.5, color: off ? AppTheme.danger : null))
              : Text(take ? 'Count the notes taken' : 'Count the notes put back', style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
        ),
        if (!_readOnly) ...[
          TextButton(onPressed: () => _countNotes(take), child: Text(has ? 'Edit' : 'Count')),
          if (has)
            TextButton(
              onPressed: () => setState(() => take ? _p.takeDenoms = null : _p.returnDenoms = null),
              child: const Text('Clear', style: TextStyle(color: AppTheme.danger)),
            ),
        ],
      ]),
    );
  }

  String? _problem() {
    if (_uploading) return 'Waiting for the bill copy to finish uploading';
    if (_p.shopId == 0) return 'Please select a shop';
    if (_p.totalTaken <= 0) return 'Enter the money taken from cash and / or bank';
    if (_p.extras.any((x) => x.amount > 0 && x.pot == null)) return 'Choose the pot the extra money came from';
    if (_p.bankTaken > 0 && _p.bankAccount == null) return 'Select the bank account the money was taken from';
    for (var i = 0; i < _bills.length; i++) {
      final b = _bills[i];
      if (b.supplierName.trim().isEmpty) return 'Bill ${i + 1}: enter the supplier name';
      if (_notInQbizo(b)) return 'Bill ${i + 1}: pick the supplier from the Qbizo list ("${b.supplierName.trim()}" is not a Qbizo supplier)';
      if (b.billAmount <= 0) return 'Bill ${i + 1}: bill amount must be greater than zero';
      if (b.paidAmount < 0) return 'Bill ${i + 1}: paid amount cannot be negative';
    }
    for (var i = 0; i < _trip.length; i++) {
      if (_trip[i].category == null) return 'Expense ${i + 1}: select the category';
      if (_trip[i].amount <= 0) return 'Expense ${i + 1}: amount must be greater than zero';
    }
    if (notesTotal(_p.takeDenoms) > 0) {
      if (_pots.isNotEmpty && !_isCashPot(_takePot)) return 'Notes taken: clear the note count (the money is not from a cash pot)';
      if (notesTotal(_p.takeDenoms) != _p.mainCash) {
        return 'Notes taken add up to ${Fmt.money(notesTotal(_p.takeDenoms))} but the cash taken is ${Fmt.money(_p.mainCash)} — count again or clear the notes';
      }
    }
    if (_round(_balance) < 0) {
      return 'Bills paid + expenses are ${Fmt.money(-_balance)} more than the money taken. Increase the money taken.';
    }
    if (_settle) {
      if (_p.settleDate == null) return 'Please enter the settlement date';
      if (_p.settleDate!.isBefore(DateUtils.dateOnly(_p.date))) return 'Settlement date cannot be before the date taken';
      if (_unallocated != 0) {
        return 'Allocate the balance of ${Fmt.money(_balance)} to cash / bank (${Fmt.money(_unallocated)} left)';
      }
      if (_p.bankReturned > 0 && _p.returnAccount == null) return 'Select the account the balance was returned to';
      if (notesTotal(_p.returnDenoms) > 0) {
        if (_pots.isNotEmpty && !_isCashPot(_retPot)) return 'Notes put back: clear the note count (the balance is not going to a cash pot)';
        if (notesTotal(_p.returnDenoms) != _p.cashReturned) {
          return 'Notes put back add up to ${Fmt.money(notesTotal(_p.returnDenoms))} but the cash returned is ${Fmt.money(_p.cashReturned)} — count again or clear the notes';
        }
      }
    }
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
    final res = await context.read<PurchaseProvider>().save(
          p: _p,
          bills: _bills,
          trip: _trip,
          settle: _settle,
          userId: user?.id ?? 0,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.ok) {
      _toast(_settle ? 'Purchase settled' : (_isNew ? 'Purchase recorded' : 'Purchase updated'));
      Navigator.pop(context, true);
    } else {
      _toast(res.message.isEmpty ? 'Could not save' : res.message, error: true);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this purchase?'),
        content: const Text('Its bills and trip expenses are removed too. This cannot be undone.'),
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
    final res = await context.read<PurchaseProvider>().delete(_p.id);
    if (!mounted) return;
    if (res.ok) {
      _toast('Purchase deleted');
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

  void _setSettle(bool on) {
    setState(() {
      _settle = on;
      _settleGen++;
      if (on) {
        _p.settleDate ??= DateUtils.dateOnly(DateTime.now());
        if (_p.cashReturned == 0 && _p.bankReturned == 0 && _balance > 0) {
          // default: give the balance back the way it was taken (cash first)
          _p.cashReturned = _round(_balance.clamp(0, _p.cashTaken).toDouble());
          _p.bankReturned = _round(_balance - _p.cashReturned);
          if (_p.bankReturned > 0) _p.returnAccount ??= _p.bankAccount;
        }
      }
    });
  }

  // ─── build ───
  @override
  Widget build(BuildContext context) {
    final prov = context.watch<PurchaseProvider>();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(_isNew ? 'New purchase' : 'Purchase #${widget.entryId}'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.textPrimary,
        elevation: 0,
        actions: [
          if (!_isNew && !_readOnly && !_loading)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
              onPressed: _delete,
            ),
        ],
      ),
      bottomNavigationBar: _loading || _loadError != null || _readOnly
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Icon(_settle ? Icons.task_alt_rounded : Icons.save_rounded),
                  label: Text(_settle ? 'Save & settle' : 'Save', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(child: Text(_loadError!, style: const TextStyle(color: AppTheme.textSecondary)))
              : AbsorbPointer(
                  absorbing: _readOnly,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      if (_readOnly)
                        _notice('Posted to the books (voucher). Unmark it on the web ERP to make changes.',
                            AppTheme.info),
                      _section('Money taken', [
                        _dateField('Date taken', _p.date, (d) => setState(() => _p.date = d)),
                        _dropdown<int>(
                          label: 'Shop',
                          value: _p.shopId == 0 ? null : _p.shopId,
                          items: prov.shops.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))).toList(),
                          onChanged: (v) => setState(() {
                            _p.shopId = v ?? 0;
                            if (!_pots.any((p) => Fmt.toInt(p['mp_id']) == _p.pot && Fmt.toInt(p['mp_shop']) == _p.shopId)) _p.pot = _savingsPot;
                            if (_p.returnPot != null && !_pots.any((p) => Fmt.toInt(p['mp_id']) == _p.returnPot && Fmt.toInt(p['mp_shop']) == _p.shopId)) _p.returnPot = null;
                            _p.extras.clear();
                            if (_p.bankAccount != null && !prov.accountsFor(_p.shopId).any((a) => a.id == _p.bankAccount)) {
                              _p.bankAccount = null;
                            }
                          }),
                        ),
                        _text('Taken by (person)', _p.person, (v) => _p.person = v),
                        _text('Purpose', _p.purpose, (v) => _p.purpose = v, hint: 'e.g. Mumbai trip – cosmetics'),
                        Row(children: [
                          Expanded(
                              child: _amount(_p.extras.isEmpty ? 'Cash taken' : 'Cash from main pot', _p.mainCash,
                                  (v) => setState(() => _p.cashTaken = ((v + _p.extraTotal) * 100).round() / 100),
                                  key: ValueKey('ct$_notesGen'))),
                          const SizedBox(width: 12),
                          Expanded(child: _amount('Bank taken', _p.bankTaken, (v) => setState(() => _p.bankTaken = v))),
                        ]),
                        if (_otherPots.isNotEmpty && (_p.cashTaken > 0 || _p.pot != null))
                          _potDropdown('Cash taken from', _p.pot ?? 0, [
                            const DropdownMenuItem(value: 0, child: Text('Cash box')),
                            ..._otherPots.map((p) => DropdownMenuItem(value: Fmt.toInt(p['mp_id']), child: Text(_potName(p), overflow: TextOverflow.ellipsis))),
                          ], (v) => setState(() {
                            _p.pot = (v ?? 0) == 0 ? null : v;
                            if (_p.returnPot != null && _p.returnPot == _p.pot) _p.returnPot = null;
                          })),
                        // Extra cash taken from other pots / my own money (part of the cash taken)
                        ..._p.extras.map(_extraRow),
                        if (!_readOnly && _extraPots.isNotEmpty)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => setState(() => _p.extras.add(PotExtra())),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Extra money from another pot'),
                            ),
                          ),
                        if (_p.extraTotal > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text('Cash taken in all: ${Fmt.money(_p.cashTaken)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        if (_isCashPot(_takePot) && (_p.mainCash > 0 || _p.takeDenoms != null)) _notesRow(true),
                        if (_p.bankTaken > 0) ...[
                          _dropdown<int>(
                            label: 'From bank account',
                            value: _p.bankAccount,
                            items: prov
                                .accountsFor(_p.shopId)
                                .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                                .toList(),
                            onChanged: (v) => setState(() => _p.bankAccount = v),
                          ),
                          _text('Bank reference / UTR', _p.bankReference, (v) => _p.bankReference = v),
                        ],
                      ]),
                      _section(
                        'Supplier bills',
                        [
                          if (_bills.isEmpty) _empty('No bills yet — add each supplier bill paid from this money.'),
                          for (var i = 0; i < _bills.length; i++) _billTile(i),
                        ],
                        action: _readOnly ? null : _addButton('Add bill', () => _editBill()),
                      ),
                      _section(
                        'Trip expenses',
                        [
                          if (_trip.isEmpty) _empty('Travel, food, courier… paid from this money.'),
                          for (var i = 0; i < _trip.length; i++) _tripTile(i, prov),
                        ],
                        action: _readOnly ? null : _addButton('Add expense', () => _editTrip()),
                      ),
                      _summary(),
                      _section('Settle', [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _settle,
                          onChanged: _setSettle,
                          activeThumbColor: AppTheme.primary,
                          title: const Text('Purchase finished — settle now', style: TextStyle(fontSize: 14)),
                          subtitle: const Text('Return the unspent balance to cash / bank',
                              style: TextStyle(fontSize: 12)),
                        ),
                        if (_settle) ...[
                          _dateField('Settlement date', _p.settleDate ?? DateTime.now(),
                              (d) => setState(() => _p.settleDate = d)),
                          Row(children: [
                            Expanded(
                                child: _amount('Cash returned', _p.cashReturned,
                                    (v) => setState(() => _p.cashReturned = v),
                                    key: ValueKey('cr$_settleGen-$_notesGen'))),
                            const SizedBox(width: 12),
                            Expanded(
                                child: _amount('Bank returned', _p.bankReturned,
                                    (v) => setState(() => _p.bankReturned = v),
                                    key: ValueKey('br$_settleGen'))),
                          ]),
                          if (_isCashPot(_retPot) && (_p.cashReturned > 0 || _p.returnDenoms != null)) _notesRow(false),
                          if (_otherPots.isNotEmpty && (_p.cashReturned > 0 || _p.returnPot != null))
                            _potDropdown('Cash returned to', _p.returnPot ?? 0, [
                              DropdownMenuItem(value: 0, child: Text('Same as taken from (${_p.pot == null ? 'Cash box' : Fmt.str(_otherPots.where((p) => Fmt.toInt(p['mp_id']) == _p.pot).firstOrNull?['mp_name'])})', overflow: TextOverflow.ellipsis)),
                              if (_p.pot != null && _cashBoxPot != null) DropdownMenuItem(value: _cashBoxPot!, child: const Text('Cash box')),
                              ..._otherPots.where((p) => Fmt.toInt(p['mp_id']) != _p.pot).map((p) => DropdownMenuItem(value: Fmt.toInt(p['mp_id']), child: Text(_potName(p, back: true), overflow: TextOverflow.ellipsis))),
                            ], (v) => setState(() => _p.returnPot = (v ?? 0) == 0 ? null : v)),
                          if (_p.bankReturned > 0)
                            _dropdown<int>(
                              label: 'Returned to account',
                              value: _p.returnAccount,
                              items: prov
                                  .accountsFor(_p.shopId)
                                  .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                                  .toList(),
                              onChanged: (v) => setState(() => _p.returnAccount = v),
                            ),
                          if (_unallocated != 0)
                            _notice('${Fmt.money(_unallocated)} of the balance is not allocated yet.', AppTheme.warning),
                        ],
                      ]),
                      _section('Remarks', [
                        _text('Remarks', _p.remarks, (v) => _p.remarks = v, lines: 3),
                      ]),
                    ],
                  ),
                ),
    );
  }

  // ─── bills ───
  Widget _billTile(int i) {
    final b = _bills[i];
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppTheme.border)),
      child: ListTile(
        onTap: _readOnly ? null : () => _editBill(i),
        leading: CircleAvatar(
          backgroundColor: AppTheme.primary.withValues(alpha: 0.1),
          child: Icon(b.filePath != null ? Icons.receipt_long_rounded : Icons.receipt_outlined,
              color: AppTheme.primary, size: 20),
        ),
        title: Text(b.supplierName.isEmpty ? 'Supplier?' : b.supplierName,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [if (b.billNo.isNotEmpty) 'Bill ${b.billNo}', 'Paid ${Fmt.money(b.paidAmount, compact: true)}'].join(' · '),
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(Fmt.money(b.billAmount, compact: true), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (b.filePath != null)
              IconButton(
                tooltip: 'View bill copy',
                icon: const Icon(Icons.visibility_outlined, size: 20),
                onPressed: () => _viewBill(b),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _editBill([int? index]) async {
    final prov = context.read<PurchaseProvider>();
    final b = index == null
        ? PurchaseBill(date: _p.date)
        : PurchaseBill(
            id: _bills[index].id,
            date: _bills[index].date,
            supplierName: _bills[index].supplierName,
            billNo: _bills[index].billNo,
            billAmount: _bills[index].billAmount,
            paidAmount: _bills[index].paidAmount,
            details: _bills[index].details,
            filePath: _bills[index].filePath,
            fileName: _bills[index].fileName,
          );
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => _BillSheet(
        bill: b,
        suppliers: prov.suppliers,
        opened: _openedSuppliers,
        canDelete: index != null,
        onUpload: _uploadInto,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result == 'delete' && index != null) {
        _bills.removeAt(index);
      } else if (result == 'save') {
        if (b.paidAmount == 0 && index == null) b.paidAmount = b.billAmount;
        index == null ? _bills.add(b) : _bills[index] = b;
      }
    });
  }

  /// Picks a photo and uploads it as the bill copy; returns true when stored.
  Future<bool> _uploadInto(PurchaseBill b, ImageSource source) async {
    final prov = context.read<PurchaseProvider>();
    final picked = await ImagePicker().pickImage(source: source, imageQuality: 70, maxWidth: 2200);
    if (picked == null || !mounted) return false;
    setState(() => _uploading = true);
    try {
      final bytes = await picked.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) throw Exception('File is too large (max 10 MB)');
      final name = picked.name.contains('.') ? picked.name : '${picked.name}.jpg';
      final (path, fileName) = await prov.uploadBill(bytes, name);
      b.filePath = path;
      b.fileName = fileName;
      if (mounted) _toast('Bill copy uploaded');
      return true;
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''), error: true);
      return false;
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _viewBill(PurchaseBill b) async {
    final bytes = await context.read<PurchaseProvider>().billFile(b.filePath!);
    if (!mounted) return;
    if (bytes == null) {
      _toast('Bill copy not found', error: true);
      return;
    }
    final isPdf = bytes.length > 4 && String.fromCharCodes(bytes.sublist(0, 4)) == '%PDF';
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: isPdf
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('This bill copy is a PDF. Open it from Purchase Money on the web ERP.'),
              )
            : InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain)),
      ),
    );
  }

  // ─── trip expenses ───
  Widget _tripTile(int i, PurchaseProvider prov) {
    final e = _trip[i];
    final cat = prov.categories.where((c) => c.id == e.category).map((c) => c.name).firstOrNull ?? 'Category?';
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppTheme.border)),
      child: ListTile(
        onTap: _readOnly ? null : () => _editTrip(i),
        leading: CircleAvatar(
          backgroundColor: AppTheme.warning.withValues(alpha: 0.12),
          child: const Icon(Icons.local_taxi_outlined, color: AppTheme.warning, size: 20),
        ),
        title: Text(cat, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: e.description.isEmpty
            ? null
            : Text(e.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
        trailing: Text(Fmt.money(e.amount, compact: true), style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  Future<void> _editTrip([int? index]) async {
    final prov = context.read<PurchaseProvider>();
    final src = index == null ? null : _trip[index];
    final e = TripExpense(
      id: src?.id ?? 0,
      date: src?.date ?? _p.date,
      category: src?.category,
      description: src?.description ?? '',
      paidTo: src?.paidTo ?? '',
      amount: src?.amount ?? 0,
      reference: src?.reference ?? '',
    );
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => _TripSheet(expense: e, categories: prov.categories, canDelete: index != null),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result == 'delete' && index != null) {
        _trip.removeAt(index);
      } else if (result == 'save') {
        index == null ? _trip.add(e) : _trip[index] = e;
      }
    });
  }

  // ─── summary ───
  Widget _summary() {
    Widget row(String l, double v, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(l, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : null))),
            Text(Fmt.money(v),
                style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2)),
      ),
      child: Column(children: [
        row('Money taken', _p.totalTaken),
        row('Bills paid', _bills.fold(0.0, (s, b) => s + b.paidAmount)),
        row('Trip expenses', _trip.fold(0.0, (s, e) => s + e.amount)),
        const Divider(),
        row('Balance', _balance, bold: true, color: _round(_balance) < 0 ? AppTheme.danger : AppTheme.primaryDark),
      ]),
    );
  }

  // ─── small widgets ───
  Widget _section(String title, List<Widget> children, {Widget? action}) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(title.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1, color: AppTheme.textSecondary)),
              ),
              ?action,
            ]),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      );

  Widget _addButton(String label, VoidCallback onTap) => TextButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: Text(label),
        style: TextButton.styleFrom(foregroundColor: AppTheme.primary, visualDensity: VisualDensity.compact),
      );

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
      );

  Widget _notice(String text, Color color) => Container(
        margin: const EdgeInsets.only(bottom: 12, top: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
      );

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  Widget _text(String label, String value, ValueChanged<String> onChanged, {String? hint, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value,
          maxLines: lines,
          decoration: _dec(label, hint: hint),
          onChanged: onChanged,
        ),
      );

  Widget _amount(String label, double value, ValueChanged<double> onChanged, {Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value == 0 ? '' : value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
          decoration: _dec(label).copyWith(prefixText: '₹ '),
          onChanged: (v) => onChanged(double.tryParse(v) ?? 0),
        ),
      );

  Widget _dropdown<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      Padding(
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

/// Bottom sheet: one supplier bill, with an optional photo of the bill.
class _BillSheet extends StatefulWidget {
  final PurchaseBill bill;
  final List<String> suppliers;   // ERP suppliers: used only when Qbizo cannot be reached
  final Set<String> opened;       // names already on the entry (allowed even if not in Qbizo)
  final bool canDelete;
  final Future<bool> Function(PurchaseBill bill, ImageSource source) onUpload;
  const _BillSheet({required this.bill, required this.suppliers, required this.opened, required this.canDelete, required this.onUpload});

  @override
  State<_BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends State<_BillSheet> {
  bool _busy = false;

  InputDecoration _dec(String l) => InputDecoration(
        labelText: l,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  String? _supplierError;

  /// Qbizo reachable: the name must be a Qbizo supplier (spelling taken from Qbizo). Offline: any typed name.
  bool _checkSupplier(PurchaseProvider prov) {
    final b = widget.bill;
    final q = prov.qbizoName(b.supplierName);
    if (q != null) b.supplierName = q;
    final bad = prov.qbizoSuppliers != null && b.supplierName.trim().isNotEmpty && q == null
        && !widget.opened.contains(PurchaseProvider.supplierKey(b.supplierName));
    setState(() => _supplierError = bad ? 'Not a Qbizo supplier — pick from the list' : null);
    return !bad;
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    final prov = context.watch<PurchaseProvider>();
    final qList = prov.qbizoSuppliers;
    final names = qList ?? widget.suppliers;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.canDelete ? 'Edit bill' : 'Add bill',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: b.supplierName),
              optionsBuilder: (v) => v.text.trim().isEmpty
                  ? (qList != null ? names.take(30) : const Iterable<String>.empty())
                  : names.where((s) => s.toLowerCase().contains(v.text.trim().toLowerCase())).take(30),
              onSelected: (s) {
                b.supplierName = s;
                setState(() => _supplierError = null);
              },
              fieldViewBuilder: (ctx, ctrl, focus, _) => TextField(
                controller: ctrl,
                focusNode: focus,
                textCapitalization: TextCapitalization.words,
                decoration: _dec(qList != null ? 'Supplier (search Qbizo) *' : 'Supplier name *').copyWith(errorText: _supplierError),
                onChanged: (v) => b.supplierName = v,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Icon(qList != null ? Icons.check_circle : Icons.wifi_off, size: 14, color: qList != null ? AppTheme.success : AppTheme.warning),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(qList != null ? 'Suppliers from Qbizo' : 'Qbizo offline — type the supplier name',
                      style: TextStyle(fontSize: 11.5, color: qList != null ? AppTheme.success : AppTheme.warning)),
                ),
                if (qList == null)
                  TextButton(
                    onPressed: prov.qbizoLoading ? null : prov.loadQbizoSuppliers,
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
                    child: Text(prov.qbizoLoading ? 'Checking…' : 'Retry', style: const TextStyle(fontSize: 12)),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: b.billNo,
              decoration: _dec('Bill no.'),
              onChanged: (v) => b.billNo = v,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  initialValue: b.billAmount == 0 ? '' : b.billAmount.toString(),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _dec('Bill amount *').copyWith(prefixText: '₹ '),
                  onChanged: (v) => b.billAmount = double.tryParse(v) ?? 0,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  initialValue: b.paidAmount == 0 ? '' : b.paidAmount.toString(),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _dec('Paid now').copyWith(prefixText: '₹ ', helperText: 'Blank = full bill'),
                  onChanged: (v) => b.paidAmount = double.tryParse(v) ?? 0,
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: b.details,
              decoration: _dec('Items / details'),
              maxLines: 2,
              onChanged: (v) => b.details = v,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Icon(b.filePath != null ? Icons.check_circle_rounded : Icons.photo_camera_outlined,
                  color: b.filePath != null ? AppTheme.success : AppTheme.textSecondary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(b.filePath != null ? (b.fileName ?? 'Bill copy attached') : 'Bill copy (photo)',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ),
              if (_busy)
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else ...[
                IconButton(
                  tooltip: 'Take photo',
                  icon: const Icon(Icons.photo_camera_rounded, color: AppTheme.primary),
                  onPressed: () => _pick(ImageSource.camera),
                ),
                IconButton(
                  tooltip: 'From gallery',
                  icon: const Icon(Icons.photo_library_rounded, color: AppTheme.primary),
                  onPressed: () => _pick(ImageSource.gallery),
                ),
              ],
            ]),
            const SizedBox(height: 16),
            Row(children: [
              if (widget.canDelete)
                TextButton(
                  onPressed: () => Navigator.pop(context, 'delete'),
                  child: const Text('Remove', style: TextStyle(color: AppTheme.danger)),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy ? null : () {
                  if (_checkSupplier(prov)) Navigator.pop(context, 'save');
                },
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
                child: const Text('Done'),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(ImageSource source) async {
    setState(() => _busy = true);
    await widget.onUpload(widget.bill, source);
    if (mounted) setState(() => _busy = false);
  }
}

/// Bottom sheet: one trip expense.
class _TripSheet extends StatelessWidget {
  final TripExpense expense;
  final List<Lookup> categories;
  final bool canDelete;
  const _TripSheet({required this.expense, required this.categories, required this.canDelete});

  InputDecoration _dec(String l) => InputDecoration(
        labelText: l,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  @override
  Widget build(BuildContext context) {
    final e = expense;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(canDelete ? 'Edit trip expense' : 'Add trip expense',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              initialValue: categories.any((c) => c.id == e.category) ? e.category : null,
              isExpanded: true,
              items: categories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
              onChanged: (v) => e.category = v,
              decoration: _dec('Category *'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: e.description,
              decoration: _dec('Description'),
              onChanged: (v) => e.description = v,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  initialValue: e.paidTo,
                  decoration: _dec('Paid to'),
                  onChanged: (v) => e.paidTo = v,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  initialValue: e.amount == 0 ? '' : e.amount.toString(),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _dec('Amount *').copyWith(prefixText: '₹ '),
                  onChanged: (v) => e.amount = double.tryParse(v) ?? 0,
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              if (canDelete)
                TextButton(
                  onPressed: () => Navigator.pop(context, 'delete'),
                  child: const Text('Remove', style: TextStyle(color: AppTheme.danger)),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => Navigator.pop(context, 'save'),
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
                child: const Text('Done'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

// ─── Count by notes (purchase money) ─────────────────────────────
const List<(String, int)> _pDenoms = [
  ('N', 500), ('N', 200), ('N', 100), ('N', 50), ('N', 20), ('N', 10),
  ('C', 20), ('C', 10), ('C', 5), ('C', 2), ('C', 1),
];

/// Notes JSON [{t, d, c}] → 'N500' → count.
Map<String, int> readNotes(String? json) {
  final out = <String, int>{};
  if (json == null || json.isEmpty) return out;
  try {
    for (final r in (jsonDecode(json) as List)) {
      final c = Fmt.toInt(r['c']);
      if (c > 0) out['${r['t']}${Fmt.toDouble(r['d']).round()}'] = c;
    }
  } catch (_) {}
  return out;
}

double notesTotal(String? json) {
  final m = readNotes(json);
  return _pDenoms.fold(0.0, (s, d) => s + (m['${d.$1}${d.$2}'] ?? 0) * d.$2);
}

String notesLine(String? json) {
  final m = readNotes(json);
  return _pDenoms.where((d) => (m['${d.$1}${d.$2}'] ?? 0) > 0)
      .map((d) => '${d.$2}${d.$1 == 'C' ? ' coin' : ''} × ${m['${d.$1}${d.$2}']}').join(' · ');
}

/// Bottom sheet: count the notes taken out of / put back in a pot. Returns the JSON ('' = no notes), null = cancelled.
class PurchaseNotesSheet extends StatefulWidget {
  final String title;
  final String? initial;
  final Map<String, int> have; // notes the pot holds now (empty = unknown)
  const PurchaseNotesSheet({super.key, required this.title, this.initial, this.have = const {}});

  @override
  State<PurchaseNotesSheet> createState() => _PurchaseNotesSheetState();
}

class _PurchaseNotesSheetState extends State<PurchaseNotesSheet> {
  late final Map<String, int> _c = readNotes(widget.initial);

  double get _total => _pDenoms.fold(0.0, (s, d) => s + (_c['${d.$1}${d.$2}'] ?? 0) * d.$2);

  String _json() {
    final used = _pDenoms.where((d) => (_c['${d.$1}${d.$2}'] ?? 0) > 0)
        .map((d) => {'t': d.$1, 'd': d.$2, 'c': _c['${d.$1}${d.$2}']}).toList();
    return used.isEmpty ? '' : jsonEncode(used);
  }

  @override
  Widget build(BuildContext context) {
    final showHave = widget.have.isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Row(children: [
              const Expanded(flex: 3, child: Text('Note', style: TextStyle(fontSize: 12, color: Colors.black54))),
              if (showHave) const Expanded(flex: 2, child: Text('Have', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: Colors.black54))),
              const SizedBox(width: 12),
              const Expanded(flex: 3, child: Text('Count', style: TextStyle(fontSize: 12, color: Colors.black54))),
              const Expanded(flex: 3, child: Text('₹', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: Colors.black54))),
            ]),
            ..._pDenoms.map((d) {
              final key = '${d.$1}${d.$2}';
              final c = _c[key] ?? 0;
              final have = widget.have[key] ?? 0;
              final over = showHave && c > have;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(flex: 3, child: Text('${d.$2}${d.$1 == 'C' ? ' coin' : ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  if (showHave) Expanded(flex: 2, child: Text('$have', textAlign: TextAlign.right, style: const TextStyle(color: Colors.black54))),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      initialValue: c == 0 ? '' : '$c',
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        enabledBorder: over
                            ? OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppTheme.danger))
                            : null,
                      ),
                      onChanged: (v) => setState(() {
                        final n = int.tryParse(v) ?? 0;
                        if (n > 0) {
                          _c[key] = n;
                        } else {
                          _c.remove(key);
                        }
                      }),
                    ),
                  ),
                  Expanded(flex: 3, child: Text(Fmt.money(c * d.$2), textAlign: TextAlign.right)),
                ]),
              );
            }),
            const Divider(),
            Row(children: [
              const Text('Total', style: TextStyle(fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(Fmt.money(_total), style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, _json()),
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
                icon: const Icon(Icons.check, size: 18),
                label: Text('Use ${Fmt.money(_total)}'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
