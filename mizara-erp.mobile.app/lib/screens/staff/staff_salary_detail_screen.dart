import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/staff_provider.dart';
import 'bill_screen.dart';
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
      ]);
      final sheet = r[0] as List<SalaryRow>;
      if (sheet.isNotEmpty) _row = sheet.first;
      _advances = r[1] as List<AdvanceEntry>;
      _purchases = r[2] as List<StaffPurchaseEntry>;
      _days = (r[3] as List<AttendanceEntry>)..sort((a, b) => a.date.compareTo(b.date));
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
              if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (_error != null)
                Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: AppTheme.danger))),
              if (!_loading && _error == null) ...[
                _section('Salary advances', Icons.payments_rounded,
                    () => _after(AdvanceFormScreen.open(context, month: widget.month, employee: r.employee))),
                if (_advances.isEmpty) _none(),
                ..._advances.map((a) => _line(
                      title: Fmt.money(a.amount),
                      sub: '${Fmt.day(a.date)} · ${a.mode}${a.accountName.isNotEmpty ? ' · ${a.accountName}' : ''}'
                          '${a.remarks.isNotEmpty ? '\n${a.remarks}' : ''}',
                      onTap: () => _after(AdvanceFormScreen.open(context, entry: a)),
                    )),
                _section('Staff purchases', Icons.shopping_bag_rounded,
                    () => _after(StaffPurchaseFormScreen.open(context, month: widget.month, employee: r.employee))),
                if (_purchases.isEmpty) _none(),
                ..._purchases.map((p) => _line(
                      title: Fmt.money(p.amount),
                      sub: '${Fmt.day(p.date)}${p.remarks.isNotEmpty ? ' · ${p.remarks}' : ''}',
                      onTap: () => _after(StaffPurchaseFormScreen.open(context, entry: p)),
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
