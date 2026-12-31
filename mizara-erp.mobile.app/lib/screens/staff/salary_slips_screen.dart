import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/my_staff.dart';
import '../../providers/staff_provider.dart';
import 'payslip_screen.dart';

Color salaryStatusColor(String status) => switch (status) {
  'Paid' => AppTheme.accent,
  'In progress' => AppTheme.primary,
  _ => AppTheme.warning,
};

/// Opens a month's slip: the frozen payslip when it was paid, else the slip worked out so far (not paid yet).
void openSalarySlip(BuildContext context, SalaryMonth m) {
  if (m.paid) {
    PayslipScreen.open(context, m.releaseId!);
  } else {
    Navigator.push(context, MaterialPageRoute(builder: (_) => SalaryDraftSlipScreen(month: m)));
  }
}

/// "My salary slips": every month of the signed-in staff member (dbo.getMyStaffHome set 9), newest first, with Paid /
/// In progress / Not released. Each month opens its own slip.
class SalarySlipsScreen extends StatefulWidget {
  const SalarySlipsScreen({super.key});

  @override
  State<SalarySlipsScreen> createState() => _SalarySlipsScreenState();
}

class _SalarySlipsScreenState extends State<SalarySlipsScreen> {
  List<SalaryMonth> _months = [];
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
      final h = await context.read<StaffProvider>().myHome(StaffProvider.monthStart(DateTime.now()));
      _months = h.salaryMonths;
      if (!h.linked) _error = 'Your login is not linked to a staff record yet. Ask your supervisor.';
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final paid = _months.where((m) => m.paid).fold(0.0, (t, m) => t + m.net);
    return Scaffold(
      appBar: AppBar(title: const Text('My Salary Slips')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: AppTheme.danger)))
            else ...[
              if (paid > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text('Paid to you so far: ${Fmt.money(paid)}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textSecondary)),
                ),
              if (_months.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No salary months yet.')),
              for (final m in _months) SalaryMonthCard(month: m),
            ],
          ],
        ),
      ),
    );
  }
}

/// One month: name, status, gross + incentives + bonus − advances − purchases = net; tap → its slip.
class SalaryMonthCard extends StatelessWidget {
  const SalaryMonthCard({super.key, required this.month});
  final SalaryMonth month;

  @override
  Widget build(BuildContext context) {
    final m = month;
    final c = salaryStatusColor(m.status);
    final deductions = m.advances + m.purchases;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: m.paid ? c.withValues(alpha: 0.4) : AppTheme.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openSalarySlip(context, m),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(m.monthName.isNotEmpty ? m.monthName : m.month, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                    child: Text(m.status, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                ]),
                const SizedBox(height: 2),
                Text(
                  m.paid
                      ? 'Paid ${Fmt.day(m.paidDate)}${m.paidMode.isNotEmpty ? ' · ${m.paidMode}' : ''}'
                      : 'Earned ${Fmt.money(m.gross)}${m.incentives + m.bonus > 0 ? ' + ${Fmt.money(m.incentives + m.bonus)} incentive / bonus' : ''}'
                          '${deductions > 0 ? ' − ${Fmt.money(deductions)} taken' : ''}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(Fmt.money(m.net), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: m.net < 0 ? AppTheme.danger : AppTheme.textPrimary)),
              Text(m.paid ? 'net paid' : 'net to pay', style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
            ]),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
          ]),
        ),
      ),
    );
  }
}

/// Slip of a month that is not paid yet: the pay worked out so far with that month's advances and staff purchases
/// (dbo.getMyStaffHome for the month). Same layout as the payslip, marked "Not paid yet".
class SalaryDraftSlipScreen extends StatefulWidget {
  const SalaryDraftSlipScreen({super.key, required this.month});
  final SalaryMonth month;

  @override
  State<SalaryDraftSlipScreen> createState() => _SalaryDraftSlipScreenState();
}

class _SalaryDraftSlipScreenState extends State<SalaryDraftSlipScreen> {
  MyStaffHome? _h;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      _h = await context.read<StaffProvider>().myHome(widget.month.start);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.month;
    return Scaffold(
      appBar: AppBar(title: Text('Salary slip · ${m.monthName}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: AppTheme.danger))))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [_slip(_h!, m)]),
    );
  }

  Widget _slip(MyStaffHome h, SalaryMonth m) {
    final p = h.pay ?? const MyPay();
    final payType = m.payType.isNotEmpty ? m.payType : h.payType;
    final rate = m.rate > 0 ? m.rate : h.rate;
    final basis = switch (payType) {
      'Daily' => '${p.days} day(s) × ${Fmt.money(rate, compact: true)}',
      'Hourly' => '${Fmt.qty(p.hours)} h × ${Fmt.money(rate, compact: true)}',
      _ => 'Monthly salary · ${p.days} day(s) attended',
    };
    final c = salaryStatusColor(m.status);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Mizara Fancy', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppTheme.primary))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
            child: Text(m.status == 'In progress' ? 'In progress' : 'Not paid yet', style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
        Text('Salary slip · ${m.monthName}', style: const TextStyle(color: AppTheme.textSecondary)),
        const Divider(height: 22),
        Text(h.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text([h.code, h.designation, h.shop].where((x) => x.isNotEmpty).join(' · '), style: const TextStyle(color: AppTheme.textSecondary)),
        const SizedBox(height: 12),
        _row('$payType pay', basis, Fmt.money(p.gross)),
        if (p.incentives > 0) _row('Incentives', '', '+ ${Fmt.money(p.incentives)}', color: AppTheme.success),
        if (p.bonus > 0) _row('Bonus', '', '+ ${Fmt.money(p.bonus)}', color: AppTheme.success),
        _row('Salary advances', '${h.advances.length} entry(ies)', '− ${Fmt.money(p.advances)}', color: AppTheme.danger),
        _row('Staff purchases', '${h.purchases.length} bill(s)', '− ${Fmt.money(p.purchases)}', color: AppTheme.danger),
        const Divider(height: 20),
        Row(children: [
          Expanded(child: Text(p.net < 0 ? 'You owe the shop' : 'Net to receive', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          Text(Fmt.money(p.net), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: p.net < 0 ? AppTheme.danger : AppTheme.accent)),
        ]),
        const SizedBox(height: 8),
        Text(
          m.status == 'In progress'
              ? 'This month is still running: the amount grows with each day worked and is final when the salary is released.'
              : 'Not released yet: the figures can still change until your supervisor releases the salary.',
          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        if (p.openDays > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${p.openDays} day(s) have no end time, so those hours are not counted yet.',
                style: const TextStyle(fontSize: 12, color: AppTheme.warning, fontWeight: FontWeight.w600)),
          ),
        if (h.additions.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Incentives & bonus', style: TextStyle(fontWeight: FontWeight.w800)),
          ...h.additions.map((a) => _row(Fmt.day(a.date), a.note, Fmt.money(a.amount))),
        ],
        if (h.advances.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Advances', style: TextStyle(fontWeight: FontWeight.w800)),
          ...h.advances.map((a) => _row(Fmt.day(a.date), a.note, Fmt.money(a.amount))),
        ],
        if (h.purchases.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Staff purchases', style: TextStyle(fontWeight: FontWeight.w800)),
          ...h.purchases.map((x) => _row(Fmt.day(x.date),
              [if (x.billNo.isNotEmpty) 'Bill ${x.billNo}', x.note].where((v) => v.isNotEmpty).join(' · '), Fmt.money(x.amount))),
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
