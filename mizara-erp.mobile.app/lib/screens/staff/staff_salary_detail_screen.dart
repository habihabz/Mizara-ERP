import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/staff_provider.dart';
import 'bill_screen.dart';
import 'payslip_screen.dart';
import '../../providers/purchase_provider.dart';
import 'staff_forms.dart';

/// One staff member's salary for a month: how the gross is worked out, every advance and staff purchase
/// (tap a bill number to see the till bill), attendance days, and the net to pay.
class StaffSalaryDetailScreen extends StatefulWidget {
  final SalaryRow row;
  final DateTime month;
  const StaffSalaryDetailScreen({super.key, required this.row, required this.month});

  @override
  State<StaffSalaryDetailScreen> createState() => _StaffSalaryDetailScreenState();
}

class _StaffSalaryDetailScreenState extends State<StaffSalaryDetailScreen> {
  late SalaryRow _row = widget.row;
  List<AdvanceEntry> _advances = [];
  List<StaffPurchaseEntry> _purchases = [];
  List<AdditionEntry> _additions = [];
  List<AttendanceEntry> _days = [];
  bool _loading = true;
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final p = context.read<StaffProvider>();
    final id = widget.row.employee;
    final end = DateTime(widget.month.year, widget.month.month + 1, 0);
    try {
      final r = await Future.wait([
        p.salarySheet(widget.month, employee: id),
        p.advances(widget.month, employee: id),
        p.purchases(widget.month, employee: id),
        p.attendances(widget.month, end, employee: id),
        p.additions(widget.month, employee: id),
      ]);
      final sheet = r[0] as List<SalaryRow>;
      if (sheet.isNotEmpty) _row = sheet.first;
      _advances = r[1] as List<AdvanceEntry>;
      _purchases = r[2] as List<StaffPurchaseEntry>;
      _days = (r[3] as List<AttendanceEntry>)..sort((a, b) => a.date.compareTo(b.date));
      _additions = r[4] as List<AdditionEntry>;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _after(Future<bool?> f) async {
    if (await f == true) {
      _changed = true;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _row;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(r.name)),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
            children: [
              Text('${StaffProvider.monthLabel(widget.month)} · ${r.payType} ${Fmt.money(r.rate, compact: true)} ${StaffProvider.payUnit(r.payType)}',
                  style: const TextStyle(color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              _calc(r),
              if (!_loading) _releaseCard(r),
              if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (_error != null)
                Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: AppTheme.danger))),
              if (!_loading && _error == null) ...[
                _section('Incentives & bonus', Icons.card_giftcard_rounded,
                    r.released ? null : () => _addAddition(r.employee)),
                if (_additions.isEmpty) _none(),
                ..._additions.map((a) => _line(
                      title: '+ ${Fmt.money(a.amount)} · ${a.type}',
                      sub: '${Fmt.day(a.date)}${a.remarks.isNotEmpty ? ' · ${a.remarks}' : ''}',
                      onTap: r.released ? null : () => _after(AdditionFormScreen.open(context, entry: a)),
                    )),
                _section('Salary advances', Icons.payments_rounded,
                    r.released ? null : () => _after(AdvanceFormScreen.open(context, month: widget.month, employee: r.employee))),
                if (_advances.isEmpty) _none(),
                ..._advances.map((a) => _line(
                      title: Fmt.money(a.amount),
                      sub: '${Fmt.day(a.date)} · ${a.mode}${a.accountName.isNotEmpty ? ' · ${a.accountName}' : ''}'
                          '${a.remarks.isNotEmpty ? '\n${a.remarks}' : ''}',
                      onTap: r.released ? null : () => _after(AdvanceFormScreen.open(context, entry: a)),
                    )),
                _section('Staff purchases', Icons.shopping_bag_rounded,
                    r.released ? null : () => _after(StaffPurchaseFormScreen.open(context, month: widget.month, employee: r.employee))),
                if (_purchases.isEmpty) _none(),
                ..._purchases.map((p) => _line(
                      title: Fmt.money(p.amount),
                      sub: '${Fmt.day(p.date)}${p.remarks.isNotEmpty ? ' · ${p.remarks}' : ''}',
                      onTap: r.released ? null : () => _after(StaffPurchaseFormScreen.open(context, entry: p)),
                      trailing: p.billNo.isEmpty
                          ? null
                          : ActionChip(
                              avatar: const Icon(Icons.receipt_long_rounded, size: 16),
                              label: Text(p.billNo),
                              onPressed: () => BillScreen.open(context, id: p.billId, no: p.billNo),
                            ),
                    )),
                _section('Attendance (${_days.length} day(s))', Icons.event_available_rounded, null),
                if (_days.isEmpty) _none(),
                ..._days.map((d) {
                  final h = AttendanceEntry.hoursBetween(d.start, d.end);
                  return _line(
                    title: Fmt.day(d.date),
                    sub: d.end == null
                        ? 'In ${AttendanceEntry.fmtTime(d.start)} · no end time'
                        : '${AttendanceEntry.fmtTime(d.start)} – ${AttendanceEntry.fmtTime(d.end)} · ${h.toStringAsFixed(2)} h',
                    warn: d.end == null,
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Incentive or bonus: ask which, then open the form.
  Future<void> _addAddition(int employee) async {
    final type = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.trending_up_rounded, color: AppTheme.success),
            title: const Text('Incentive'),
            subtitle: const Text('e.g. sales target reached'),
            onTap: () => Navigator.pop(ctx, 'Incentive'),
          ),
          ListTile(
            leading: const Icon(Icons.card_giftcard_rounded, color: AppTheme.success),
            title: const Text('Bonus'),
            subtitle: const Text('e.g. festival or yearly bonus'),
            onTap: () => Navigator.pop(ctx, 'Bonus'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (type == null || !mounted) return;
    _after(AdditionFormScreen.open(context, month: widget.month, employee: employee, type: type));
  }

  // ───────── release (pay) the salary ─────────
  Widget _releaseCard(SalaryRow r) {
    if (r.released) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        decoration: BoxDecoration(
            color: AppTheme.accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.35))),
        child: Row(children: [
          const Icon(Icons.check_circle_rounded, color: AppTheme.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Paid ${Fmt.day(r.paidDate)} by ${r.paidMode} · month locked',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.accent)),
          ),
          IconButton(tooltip: 'Payslip', icon: const Icon(Icons.description_rounded), onPressed: () => PayslipScreen.open(context, r.releaseId!)),
          IconButton(tooltip: 'Undo release', icon: const Icon(Icons.undo_rounded, color: AppTheme.danger), onPressed: () => _unrelease(r)),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: r.openDays > 0 ? null : () => _release(r),
          icon: const Icon(Icons.send_rounded),
          label: Text(r.openDays > 0 ? 'Fix days without end time to release' : 'Release salary (payslip)'),
        ),
      ),
    );
  }

  Future<void> _release(SalaryRow r) async {
    final staff = context.read<StaffProvider>();
    final purchases = context.read<PurchaseProvider>();
    await purchases.loadLookups();
    if (!mounted) return;
    String mode = 'Cash';
    int? account;
    DateTime paid = DateTime.now();
    final remarks = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Release ${r.name} · ${StaffProvider.monthLabel(widget.month)}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text('Net ${Fmt.money(r.net)}. The figures are frozen as a payslip the staff member can see, and the month is locked.',
                style: const TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Cash', label: Text('Cash'), icon: Icon(Icons.payments_outlined)),
                ButtonSegment(value: 'Bank', label: Text('Bank'), icon: Icon(Icons.account_balance_outlined)),
              ],
              selected: {mode},
              onSelectionChanged: (v) => set(() => mode = v.first),
            ),
            if (mode == 'Bank') ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: account,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Bank account *', border: OutlineInputBorder()),
                items: purchases.accounts.map((x) => DropdownMenuItem(value: x.id, child: Text(x.name))).toList(),
                onChanged: (v) => set(() => account = v),
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded),
              label: Text('Paid on ${Fmt.day(paid)}'),
              onPressed: () async {
                final d = await showDatePicker(context: ctx, initialDate: paid, firstDate: DateTime(2020), lastDate: DateTime.now());
                if (d != null) set(() => paid = d);
              },
            ),
            const SizedBox(height: 10),
            TextField(controller: remarks, decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder())),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: mode == 'Bank' && account == null ? null : () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Release salary'),
            ),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final res = await staff.releaseSalary(
        employee: r.employee, month: widget.month, mode: mode, account: account, paidDate: paid, remarks: remarks.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message), backgroundColor: res.ok ? AppTheme.accent : AppTheme.danger));
    if (res.ok) {
      _changed = true;
      _load();
    }
  }

  Future<void> _unrelease(SalaryRow r) async {
    final staff = context.read<StaffProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Undo the release?'),
        content: const Text('The payslip is removed and the month can be edited again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Undo release')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final res = await staff.unreleaseSalary(r.releaseId!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message), backgroundColor: res.ok ? AppTheme.accent : AppTheme.danger));
    if (res.ok) {
      _changed = true;
      _load();
    }
  }

  Widget _calc(SalaryRow r) {
    final basis = switch (r.payType) {
      'Daily' => '${r.days} day(s) × ${Fmt.money(r.rate, compact: true)}',
      'Hourly' => '${Fmt.qty(r.hours)} h × ${Fmt.money(r.rate, compact: true)}',
      _ => 'Monthly salary',
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
      child: Column(children: [
        _calcRow('Gross pay', basis, Fmt.money(r.gross)),
        if (r.incentives > 0) _calcRow('Incentives', '', '+ ${Fmt.money(r.incentives)}', color: AppTheme.success),
        if (r.bonus > 0) _calcRow('Bonus', '', '+ ${Fmt.money(r.bonus)}', color: AppTheme.success),
        _calcRow('Advances', '${r.advanceCount} entry(ies)', '− ${Fmt.money(r.advances)}', color: AppTheme.danger),
        _calcRow('Staff purchases', '${r.purchaseCount} bill(s)', '− ${Fmt.money(r.purchases)}', color: AppTheme.danger),
        const Divider(height: 20),
        Row(children: [
          Expanded(
              child: Text(r.net < 0 ? 'Staff owes the shop' : 'Net to pay',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          Text(Fmt.money(r.net),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: r.net < 0 ? AppTheme.danger : AppTheme.accent)),
        ]),
        if (r.openDays > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('${r.openDays} attendance day(s) have no end time, so those hours are not counted.',
                style: const TextStyle(fontSize: 12, color: AppTheme.warning, fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }

  Widget _calcRow(String label, String sub, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(sub, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ]),
          ),
          Text(value, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
        ]),
      );

  Widget _section(String title, IconData icon, VoidCallback? onAdd) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 0, 6),
        child: Row(children: [
          Icon(icon, size: 18, color: AppTheme.primary),
          const SizedBox(width: 6),
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800))),
          if (onAdd != null) TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add')),
        ]),
      );

  Widget _none() => const Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Text('None', style: TextStyle(color: AppTheme.textMuted)),
      );

  Widget _line({required String title, required String sub, VoidCallback? onTap, Widget? trailing, bool warn = false}) => Card(
        margin: const EdgeInsets.only(bottom: 6),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppTheme.border)),
        child: ListTile(
          dense: true,
          onTap: onTap,
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(sub, style: TextStyle(color: warn ? AppTheme.warning : null)),
          trailing: trailing ?? (onTap == null ? null : const Icon(Icons.edit_outlined, size: 18)),
        ),
      );
}
