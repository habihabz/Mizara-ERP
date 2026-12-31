import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/my_staff.dart';
import '../../providers/staff_provider.dart';

/// A released salary (dbo.getSalarySlip): the staff member's own, or anyone's for a supervisor.
class PayslipScreen extends StatefulWidget {
  final int id;
  const PayslipScreen({super.key, required this.id});

  static Future<void> open(BuildContext context, int id) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => PayslipScreen(id: id)));

  @override
  State<PayslipScreen> createState() => _PayslipScreenState();
}

class _PayslipScreenState extends State<PayslipScreen> {
  PayslipDetail? _d;
  bool _loading = true;
  String? _error;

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
    try {
      _d = await context.read<StaffProvider>().payslip(widget.id);
      if (_d == null) _error = 'Payslip not found';
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      appBar: AppBar(title: Text(d == null ? 'Payslip' : 'Payslip · ${d.slip.monthName}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: AppTheme.danger))))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [_slip(d!)]),
    );
  }

  Widget _slip(PayslipDetail d) {
    final s = d.slip;
    final basis = switch (s.payType) {
      'Daily' => '${s.days} day(s) × ${Fmt.money(s.rate, compact: true)}',
      'Hourly' => '${Fmt.qty(s.hours)} h × ${Fmt.money(s.rate, compact: true)}',
      _ => 'Monthly salary · ${s.days} day(s) attended',
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Mizara Fancy', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppTheme.primary)),
        Text('Payslip · ${s.monthName}', style: const TextStyle(color: AppTheme.textSecondary)),
        const Divider(height: 22),
        Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text([s.code, s.designation, s.shop].where((x) => x.isNotEmpty).join(' · '),
            style: const TextStyle(color: AppTheme.textSecondary)),
        const SizedBox(height: 12),
        _row('${s.payType} pay', basis, Fmt.money(s.gross)),
        if (s.incentives > 0) _row('Incentives', '', '+ ${Fmt.money(s.incentives)}', color: AppTheme.success),
        if (s.bonus > 0) _row('Bonus', '', '+ ${Fmt.money(s.bonus)}', color: AppTheme.success),
        _row('Salary advances', '${d.advances.length} entry(ies)', '− ${Fmt.money(s.advances)}', color: AppTheme.danger),
        _row('Staff purchases', '${d.purchases.length} bill(s)', '− ${Fmt.money(s.purchases)}', color: AppTheme.danger),
        const Divider(height: 20),
        Row(children: [
          const Expanded(child: Text('Net paid', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          Text(Fmt.money(s.net), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: AppTheme.accent)),
        ]),
        const SizedBox(height: 10),
        Text(
          'Paid ${Fmt.day(s.paidDate)} by ${s.paidMode}${s.accountName.isNotEmpty ? ' (${s.accountName})' : ''}'
          '${s.releasedBy.isNotEmpty ? ' · released by ${s.releasedBy}' : ''}${s.remarks.isNotEmpty ? '\n${s.remarks}' : ''}',
          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        if (d.additions.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Incentives & bonus', style: TextStyle(fontWeight: FontWeight.w800)),
          ...d.additions.map((a) => _row(Fmt.day(a.date), a.note, Fmt.money(a.amount))),
        ],
        if (d.advances.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Advances', style: TextStyle(fontWeight: FontWeight.w800)),
          ...d.advances.map((a) => _row(Fmt.day(a.date), a.note, Fmt.money(a.amount))),
        ],
        if (d.purchases.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Staff purchases', style: TextStyle(fontWeight: FontWeight.w800)),
          ...d.purchases.map((p) => _row(Fmt.day(p.date),
              [if (p.billNo.isNotEmpty) 'Bill ${p.billNo}', p.note].where((x) => x.isNotEmpty).join(' · '), Fmt.money(p.amount))),
        ],
      ]),
    );
  }

  Widget _row(String label, String sub, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
        ]),
      );
}
