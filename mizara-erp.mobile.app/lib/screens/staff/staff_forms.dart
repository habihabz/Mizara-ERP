import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/purchase_provider.dart';
import '../../providers/staff_provider.dart';
import 'bill_screen.dart';

/// Shared form pieces for the salary advance and staff purchase forms.
mixin _FormBits<T extends StatefulWidget> on State<T> {
  InputDecoration dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  void toast(String msg, {bool error = false}) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
        behavior: SnackBarBehavior.floating,
      ));

  Widget staffField(int value, ValueChanged<int> onChanged) {
    final staff = context.watch<StaffProvider>();
    final list = staff.activeStaff;
    final current = staff.byId(value);
    // Tap → search sheet: type to filter the staff list instantly.
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () async {
          final picked = await showModalBottomSheet<int>(
            context: context,
            isScrollControlled: true,
            builder: (ctx) => _StaffSearchSheet(names: [for (final s in list) (s.id, s.name, s.payType)]),
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          decoration: dec('Staff *').copyWith(suffixIcon: const Icon(Icons.search)),
          child: Text(current == null ? 'Tap to search staff' : current.name,
              style: TextStyle(color: current == null ? AppTheme.textSecondary : null), overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }

  Widget dateField(String label, DateTime value, ValueChanged<DateTime> onPicked) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          onTap: () async {
            final d = await showDatePicker(
                context: context, initialDate: value, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)));
            if (d != null) onPicked(DateUtils.dateOnly(d));
          },
          child: InputDecorator(
            decoration: dec(label).copyWith(suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18)),
            child: Text(Fmt.day(value)),
          ),
        ),
      );

  /// Salary month the amount is deducted from: previous, this and next month around [value].
  Widget monthField(DateTime value, ValueChanged<DateTime> onChanged, {String label = 'Deduct from salary of'}) {
    final now = StaffProvider.monthStart(DateTime.now());
    final options = <DateTime>{
      for (var i = -3; i <= 1; i++) DateTime(now.year, now.month + i, 1),
      StaffProvider.monthStart(value),
    }.toList()
      ..sort();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<DateTime>(
        initialValue: StaffProvider.monthStart(value),
        isExpanded: true,
        decoration: dec(label),
        items: options.map((m) => DropdownMenuItem(value: m, child: Text(StaffProvider.monthLabel(m)))).toList(),
        onChanged: (v) => v == null ? null : onChanged(v),
      ),
    );
  }

  Widget amountField(double value, ValueChanged<double> onChanged, {Key? key, String label = 'Amount *'}) => Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value == 0 ? '' : value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
          decoration: dec(label).copyWith(prefixText: '₹ '),
          onChanged: (v) => onChanged(double.tryParse(v) ?? 0),
        ),
      );

  Widget remarksField(String value, ValueChanged<String> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value,
          maxLength: 500,
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: dec('Remarks'),
          onChanged: onChanged,
        ),
      );

  Future<bool> confirmDelete(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: AppTheme.danger))),
          ],
        ),
      ) ==
      true;

  Widget saveButton(bool saving, String label, VoidCallback onPressed) => SizedBox(
        height: 50,
        child: ElevatedButton.icon(
          onPressed: saving ? null : onPressed,
          icon: saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check_rounded),
          label: Text(label),
        ),
      );
}

// ═══════════════════════════ Salary advance ═══════════════════════════
class AdvanceFormScreen extends StatefulWidget {
  final AdvanceEntry? entry;
  final DateTime? month;
  final int employee;
  const AdvanceFormScreen({super.key, this.entry, this.month, this.employee = 0});

  /// Pops true when saved or deleted.
  static Future<bool?> open(BuildContext context, {AdvanceEntry? entry, DateTime? month, int employee = 0}) =>
      Navigator.push<bool>(
          context, MaterialPageRoute(builder: (_) => AdvanceFormScreen(entry: entry, month: month, employee: employee)));

  @override
  State<AdvanceFormScreen> createState() => _AdvanceFormScreenState();
}

class _AdvanceFormScreenState extends State<AdvanceFormScreen> with _FormBits {
  late AdvanceEntry _a;
  bool _saving = false;
  bool get _isNew => _a.id == 0;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _a = e == null
        ? AdvanceEntry(employee: widget.employee, month: widget.month ?? DateTime.now())
        : AdvanceEntry(
            id: e.id, employee: e.employee, employeeName: e.employeeName, date: e.date, month: e.month, amount: e.amount,
            mode: e.mode, account: e.account, accountName: e.accountName, remarks: e.remarks, createdBy: e.createdBy);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<StaffProvider>().loadStaff();
      context.read<PurchaseProvider>().loadLookups();
    });
  }

  Future<void> _save() async {
    String? problem;
    if (_a.employee == 0) {
      problem = 'Please select a staff member';
    } else if (_a.amount <= 0) {
      problem = 'Amount must be more than zero';
    } else if (_a.mode == 'Bank' && _a.account == null) {
      problem = 'Please select the bank account';
    }
    if (problem != null) return toast(problem, error: true);
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    final res = await context.read<StaffProvider>().saveAdvance(_a, user?.id ?? 0);
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.ok) {
      toast(res.message.isEmpty ? 'Saved' : res.message);
      Navigator.pop(context, true);
    } else {
      toast(res.message.isEmpty ? 'Could not save' : res.message, error: true);
    }
  }

  Future<void> _delete() async {
    if (!await confirmDelete('Delete this advance?', '${_a.employeeName} · ${Fmt.money(_a.amount)}')) return;
    if (!mounted) return;
    final res = await context.read<StaffProvider>().deleteAdvance(_a.id);
    if (!mounted) return;
    if (res.ok) {
      toast('Advance deleted');
      Navigator.pop(context, true);
    } else {
      toast(res.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = context.watch<PurchaseProvider>().accounts;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Salary Advance' : 'Edit Advance'),
        actions: [
          if (!_isNew) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: _saving ? null : _delete),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            staffField(_a.employee, (v) => setState(() => _a.employee = v)),
            dateField('Date given *', _a.date, (d) => setState(() => _a.date = d)),
            monthField(_a.month, (m) => setState(() => _a.month = m)),
            amountField(_a.amount, (v) => _a.amount = v),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Cash', label: Text('Cash'), icon: Icon(Icons.payments_outlined)),
                  ButtonSegment(value: 'Bank', label: Text('Bank'), icon: Icon(Icons.account_balance_outlined)),
                ],
                selected: {_a.mode},
                onSelectionChanged: (s) => setState(() => _a.mode = s.first),
              ),
            ),
            if (_a.mode == 'Bank')
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<int>(
                  initialValue: accounts.any((x) => x.id == _a.account) ? _a.account : null,
                  isExpanded: true,
                  decoration: dec('Bank account *'),
                  items: accounts.map((x) => DropdownMenuItem(value: x.id, child: Text(x.name))).toList(),
                  onChanged: (v) => setState(() => _a.account = v),
                ),
              ),
            remarksField(_a.remarks, (v) => _a.remarks = v),
            const SizedBox(height: 4),
            saveButton(_saving, _isNew ? 'Save Advance' : 'Update Advance', _save),
            if (_a.createdBy.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Entered by ${_a.createdBy}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════ Incentive / bonus ═══════════════════════════
class AdditionFormScreen extends StatefulWidget {
  final AdditionEntry? entry;
  final DateTime? month;
  final int employee;
  final String type;
  const AdditionFormScreen({super.key, this.entry, this.month, this.employee = 0, this.type = 'Incentive'});

  /// Pops true when saved or deleted.
  static Future<bool?> open(BuildContext context, {AdditionEntry? entry, DateTime? month, int employee = 0, String type = 'Incentive'}) =>
      Navigator.push<bool>(context,
          MaterialPageRoute(builder: (_) => AdditionFormScreen(entry: entry, month: month, employee: employee, type: type)));

  @override
  State<AdditionFormScreen> createState() => _AdditionFormScreenState();
}

class _AdditionFormScreenState extends State<AdditionFormScreen> with _FormBits {
  late AdditionEntry _a;
  bool _saving = false;
  bool get _isNew => _a.id == 0;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _a = e == null
        ? AdditionEntry(employee: widget.employee, type: widget.type, month: widget.month ?? DateTime.now())
        : AdditionEntry(
            id: e.id, employee: e.employee, employeeName: e.employeeName, type: e.type, date: e.date, month: e.month,
            amount: e.amount, remarks: e.remarks, createdBy: e.createdBy);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<StaffProvider>().loadStaff());
  }

  Future<void> _save() async {
    String? problem;
    if (_a.employee == 0) {
      problem = 'Please select a staff member';
    } else if (_a.amount <= 0) {
      problem = 'Amount must be more than zero';
    }
    if (problem != null) return toast(problem, error: true);
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    final res = await context.read<StaffProvider>().saveAddition(_a, user?.id ?? 0);
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.ok) {
      toast(res.message.isEmpty ? 'Saved' : res.message);
      Navigator.pop(context, true);
    } else {
      toast(res.message.isEmpty ? 'Could not save' : res.message, error: true);
    }
  }

  Future<void> _delete() async {
    if (!await confirmDelete('Delete this ${_a.type.toLowerCase()}?', '${_a.employeeName} · ${Fmt.money(_a.amount)}')) return;
    if (!mounted) return;
    final res = await context.read<StaffProvider>().deleteAddition(_a.id);
    if (!mounted) return;
    if (res.ok) {
      toast('${_a.type} deleted');
      Navigator.pop(context, true);
    } else {
      toast(res.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? _a.type : 'Edit ${_a.type}'),
        actions: [
          if (!_isNew) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: _saving ? null : _delete),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Incentive', label: Text('Incentive'), icon: Icon(Icons.trending_up_rounded)),
                  ButtonSegment(value: 'Bonus', label: Text('Bonus'), icon: Icon(Icons.card_giftcard_rounded)),
                ],
                selected: {_a.type},
                onSelectionChanged: (s) => setState(() => _a.type = s.first),
              ),
            ),
            staffField(_a.employee, (v) => setState(() => _a.employee = v)),
            dateField('Date *', _a.date, (d) => setState(() => _a.date = d)),
            monthField(_a.month, (m) => setState(() => _a.month = m), label: 'Add to salary of'),
            amountField(_a.amount, (v) => _a.amount = v),
            remarksField(_a.remarks, (v) => _a.remarks = v),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Paid with the salary of that month when it is released.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
            saveButton(_saving, _isNew ? 'Save ${_a.type}' : 'Update ${_a.type}', _save),
            if (_a.createdBy.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Entered by ${_a.createdBy}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════ Staff purchase ═══════════════════════════
class StaffPurchaseFormScreen extends StatefulWidget {
  final StaffPurchaseEntry? entry;
  final DateTime? month;
  final int employee;
  const StaffPurchaseFormScreen({super.key, this.entry, this.month, this.employee = 0});

  /// Pops true when saved or deleted.
  static Future<bool?> open(BuildContext context, {StaffPurchaseEntry? entry, DateTime? month, int employee = 0}) =>
      Navigator.push<bool>(context,
          MaterialPageRoute(builder: (_) => StaffPurchaseFormScreen(entry: entry, month: month, employee: employee)));

  @override
  State<StaffPurchaseFormScreen> createState() => _StaffPurchaseFormScreenState();
}

class _StaffPurchaseFormScreenState extends State<StaffPurchaseFormScreen> with _FormBits {
  late StaffPurchaseEntry _p;
  late final TextEditingController _billCtrl;
  bool _saving = false;
  bool _finding = false;
  String? _billError;
  QbizoRow? _bill;
  int _amountKey = 0; // rebuilds the amount field when the bill fills it
  bool get _isNew => _p.id == 0;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _p = e == null
        ? StaffPurchaseEntry(employee: widget.employee, month: widget.month ?? DateTime.now())
        : StaffPurchaseEntry(
            id: e.id, employee: e.employee, employeeName: e.employeeName, date: e.date, month: e.month, billNo: e.billNo,
            billId: e.billId, amount: e.amount, remarks: e.remarks, createdBy: e.createdBy);
    _billCtrl = TextEditingController(text: _p.billNo);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<StaffProvider>().loadStaff());
  }

  @override
  void dispose() {
    _billCtrl.dispose();
    super.dispose();
  }

  /// Looks the bill up in the till and fills the amount and date from it.
  Future<void> _findBill() async {
    final no = _billCtrl.text.trim();
    if (no.isEmpty) return toast('Enter the bill number', error: true);
    FocusScope.of(context).unfocus();
    setState(() {
      _finding = true;
      _billError = null;
      _bill = null;
    });
    try {
      final rows = await QbizoApi.rows('bill', {'no': no});
      if (rows.isEmpty) {
        _billError = 'Bill $no was not found in the till';
      } else {
        final b = rows.first;
        _bill = b;
        _p.billNo = no;
        _p.billId = Fmt.toInt(b['id']);
        _p.amount = double.parse(Fmt.toDouble(b['total']).toStringAsFixed(2));
        final d = Fmt.date(b['date']);
        if (d != null) {
          _p.date = DateUtils.dateOnly(d);
        }
        _amountKey++;
      }
    } on QbizoNoAccess {
      _billError = 'Your role cannot open till reports — enter the amount by hand.';
    } on QbizoSignedOut {
      _billError = 'Please sign in again.';
    } catch (e) {
      _billError = e.toString();
    }
    if (mounted) setState(() => _finding = false);
  }

  Future<void> _save() async {
    _p.billNo = _billCtrl.text.trim();
    String? problem;
    if (_p.employee == 0) {
      problem = 'Please select a staff member';
    } else if (_p.amount <= 0) {
      problem = 'Amount must be more than zero';
    }
    if (problem != null) return toast(problem, error: true);
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    final res = await context.read<StaffProvider>().savePurchase(_p, user?.id ?? 0);
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.ok) {
      toast(res.message.isEmpty ? 'Saved' : res.message);
      Navigator.pop(context, true);
    } else {
      toast(res.message.isEmpty ? 'Could not save' : res.message, error: true);
    }
  }

  Future<void> _delete() async {
    if (!await confirmDelete('Delete this staff purchase?',
        '${_p.employeeName} · ${Fmt.money(_p.amount)}${_p.billNo.isNotEmpty ? ' · bill ${_p.billNo}' : ''}')) {
      return;
    }
    if (!mounted) return;
    final res = await context.read<StaffProvider>().deletePurchase(_p.id);
    if (!mounted) return;
    if (res.ok) {
      toast('Staff purchase deleted');
      Navigator.pop(context, true);
    } else {
      toast(res.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _bill;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Staff Purchase' : 'Edit Staff Purchase'),
        actions: [
          if (!_isNew) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: _saving ? null : _delete),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            staffField(_p.employee, (v) => setState(() => _p.employee = v)),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextField(
                    controller: _billCtrl,
                    maxLength: 30,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _findBill(),
                    onChanged: (_) => setState(() {
                      _p.billId = null;
                      _bill = null;
                      _billError = null;
                    }),
                    decoration: dec('Till bill number', hint: 'Printed on the receipt'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton.tonal(
                    onPressed: _finding ? null : _findBill,
                    child: _finding
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Find'),
                  ),
                ),
              ]),
            ),
            if (b != null)
              _info(Icons.check_circle_rounded, AppTheme.success,
                  'Bill ${b['bill_no']} · ${Fmt.day(b['date'])} ${Fmt.str(b['time'])} · ${Fmt.toInt(b['lines'])} item(s) · ${Fmt.money(b['total'])}'),
            if (_billError != null) _info(Icons.error_outline_rounded, AppTheme.danger, _billError!),
            if (_billCtrl.text.trim().isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => BillScreen.open(context, id: _p.billId, no: _billCtrl.text.trim()),
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: const Text('View bill'),
                ),
              ),
            const SizedBox(height: 6),
            dateField('Date *', _p.date, (d) => setState(() => _p.date = d)),
            monthField(_p.month, (m) => setState(() => _p.month = m)),
            amountField(_p.amount, (v) => _p.amount = v, key: ValueKey('amt-$_amountKey'), label: 'Amount to deduct *'),
            remarksField(_p.remarks, (v) => _p.remarks = v),
            const SizedBox(height: 4),
            saveButton(_saving, _isNew ? 'Save Staff Purchase' : 'Update Staff Purchase', _save),
            if (_p.createdBy.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Entered by ${_p.createdBy}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _info(IconData icon, Color color, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Staff list with instant search (name); pops the chosen staff id.
class _StaffSearchSheet extends StatefulWidget {
  final List<(int, String, String)> names;
  const _StaffSearchSheet({required this.names});

  @override
  State<_StaffSearchSheet> createState() => _StaffSearchSheetState();
}

class _StaffSearchSheetState extends State<_StaffSearchSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.names.where((s) => q.isEmpty || s.$2.toLowerCase().contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Type to search staff…', prefixIcon: Icon(Icons.search), isDense: true, border: OutlineInputBorder()),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('No staff found'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(list[i].$2),
                      subtitle: Text(list[i].$3),
                      onTap: () => Navigator.pop(context, list[i].$1),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}
