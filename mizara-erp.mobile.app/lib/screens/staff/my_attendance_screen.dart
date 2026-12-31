import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/my_staff.dart';
import '../../providers/auth_provider.dart';
import '../../providers/staff_provider.dart';
import 'bill_screen.dart';
import 'payslip_screen.dart';
import 'salary_slips_screen.dart';

/// Every staff member's own page: start / end my day (start only inside the shop — phone GPS near the shop pin
/// or the shop Wi-Fi), this month's pay so far, last payout, advances, staff purchases, attendance of any month and
/// released payslips. Shows only the signed-in user's data (dbo.getMyStaffHome).
class MyAttendanceScreen extends StatefulWidget {
  const MyAttendanceScreen({super.key});

  @override
  State<MyAttendanceScreen> createState() => _MyAttendanceScreenState();
}

class _MyAttendanceScreenState extends State<MyAttendanceScreen> {
  DateTime _month = StaffProvider.monthStart(DateTime.now());
  MyStaffHome? _home;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _isCurrent => _month.year == DateTime.now().year && _month.month == DateTime.now().month;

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
      _home = await context.read<StaffProvider>().myHome(_month);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  void _shift(int months) {
    final next = DateTime(_month.year, _month.month + months, 1);
    if (next.isAfter(DateTime.now())) return;
    _month = next;
    _load();
  }

  /// Staff who may work at more than one shop pick where they are today (home shop first).
  Future<int?> _chooseShop(MyStaffHome h) async {
    if (h.shops.length <= 1) return 0;
    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Which shop are you at today?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          ...h.shops.map((s) => ListTile(
                leading: Icon(s.home ? Icons.home_rounded : Icons.storefront_rounded, color: AppTheme.primary),
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(s.home ? 'Home shop' : (s.locationSet ? 'Other shop' : 'Check-in area not set up')),
                enabled: s.locationSet,
                onTap: () => Navigator.pop(ctx, s.id),
              )),
        ]),
      ),
    );
  }

  Future<void> _day(bool start) async {
    final staff = context.read<StaffProvider>();
    var shop = 0;
    if (start && _home != null) {
      final picked = await _chooseShop(_home!);
      if (picked == null || !mounted) return;
      shop = picked;
    }
    if (!start) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('End your day?'),
          content: const Text('Your end time will be saved now.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('End day')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    final (res, note) = await staff.myDay(start: start, shop: shop);
    if (!mounted) return;
    setState(() => _busy = false);
    final msg = res.ok || note == null ? res.message : '${res.message}\n($note)';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: res.ok ? AppTheme.accent : AppTheme.danger,
      duration: Duration(seconds: res.ok ? 3 : 6),
    ));
    if (res.ok) _load();
  }

  @override
  Widget build(BuildContext context) {
    final h = _home;
    final canSeeBills = context.watch<AuthProvider>().can('staff_salary');
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Attendance & Pay'),
        actions: [
          if (h != null && h.linked)
            IconButton(
              tooltip: 'My salary slips',
              icon: const Icon(Icons.receipt_long_rounded),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalarySlipsScreen())),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
          children: [
            if (h != null && h.linked)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                child: Text(
                  [h.name, h.designation, h.shop].where((s) => s.isNotEmpty).join(' · '),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
                ),
              ),
            if (h != null && h.linked && _isCurrent) _todayCard(h),
            _monthBar(),
            if (_loading) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            if (_error != null) _message(Icons.error_outline_rounded, _error!, AppTheme.danger),
            if (!_loading && _error == null && h != null && !h.linked)
              _message(Icons.link_off_rounded,
                  'Your login is not linked to a staff record yet. Ask your supervisor to pick your login on your Employee record.',
                  AppTheme.warning),
            if (!_loading && _error == null && h != null && h.linked) ...[
              _payCard(h),
              if (h.lastPayout != null && _isCurrent) _lastPayout(h.lastPayout!),
              if (h.salaryMonths.isNotEmpty) ...[
                _section('My salary slips', Icons.receipt_long_rounded, h.salaryMonths.length),
                ...h.salaryMonths.take(6).map((m) => SalaryMonthCard(month: m)),
                if (h.salaryMonths.length > 6)
                  TextButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalarySlipsScreen())),
                    icon: const Icon(Icons.list_alt_rounded),
                    label: Text('All ${h.salaryMonths.length} months'),
                  ),
              ],
              if (h.additions.isNotEmpty) ...[
                _section('Incentives & bonus', Icons.card_giftcard_rounded, h.additions.length),
                ...h.additions.map((a) => _line('+ ${Fmt.money(a.amount)}', '${Fmt.day(a.date)}${a.note.isNotEmpty ? ' · ${a.note}' : ''}')),
              ],
              _section('Salary advances', Icons.payments_rounded, h.advances.length),
              if (h.advances.isEmpty) _none(),
              ...h.advances.map((a) => _line(Fmt.money(a.amount), '${Fmt.day(a.date)}${a.note.isNotEmpty ? ' · ${a.note}' : ''}')),
              _section('Staff purchases', Icons.shopping_bag_rounded, h.purchases.length),
              if (h.purchases.isEmpty) _none(),
              ...h.purchases.map((p) => _line(
                    Fmt.money(p.amount),
                    '${Fmt.day(p.date)}${p.billNo.isNotEmpty ? ' · Bill ${p.billNo}' : ''}${p.note.isNotEmpty ? ' · ${p.note}' : ''}',
                    trailing: canSeeBills && p.billNo.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.receipt_long_rounded),
                            tooltip: 'View bill',
                            onPressed: () => BillScreen.open(context, id: p.billId, no: p.billNo))
                        : null,
                  )),
              _section('Attendance', Icons.event_available_rounded, h.attendance.length),
              if (h.attendance.isEmpty) _none(),
              ...h.attendance.map(_dayLine),
              if (h.payslips.isNotEmpty && h.salaryMonths.isEmpty) ...[
                _section('My payslips', Icons.description_rounded, h.payslips.length),
                ...h.payslips.map((s) => _line(
                      s.monthName.isNotEmpty ? s.monthName : s.month,
                      'Paid ${Fmt.day(s.paidDate)} · ${s.paidMode}',
                      value: Fmt.money(s.net),
                      onTap: () => PayslipScreen.open(context, s.id),
                    )),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // ───────── today ─────────
  Widget _todayCard(MyStaffHome h) {
    final String title;
    final String sub;
    final Color color;
    if (!h.startedToday) {
      title = 'Not started today';
      sub = h.canStartSomewhere
          ? (h.shops.length > 1
              ? 'Start your day inside the shop you work at today (location or shop Wi-Fi).'
              : 'Start your day when you are inside the shop (location or shop Wi-Fi).')
          : 'Your shop location is not set up yet — ask your supervisor.';
      color = AppTheme.warning;
    } else if (!h.finishedToday) {
      title = 'Started at ${h.todayStart}';
      sub = 'Working${h.todayShop.isNotEmpty ? ' at ${h.todayShop}' : ''}${h.todayMethod.isNotEmpty ? ' · checked in by ${h.todayMethod}' : ''}';
      color = AppTheme.accent;
    } else {
      title = '${h.todayStart} – ${h.todayEnd}';
      sub = 'Day finished · ${h.todayHours.toStringAsFixed(2)} h';
      color = AppTheme.primary;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(h.finishedToday ? Icons.check_circle_rounded : Icons.schedule_rounded, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: color))),
        ]),
        const SizedBox(height: 4),
        Text(sub, style: const TextStyle(color: AppTheme.textSecondary)),
        if (!h.finishedToday) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: h.startedToday ? AppTheme.danger : AppTheme.accent),
              onPressed: _busy || (!h.startedToday && !h.canStartSomewhere) ? null : () => _day(!h.startedToday),
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(h.startedToday ? Icons.logout_rounded : Icons.login_rounded),
              label: Text(_busy ? 'Checking location…' : (h.startedToday ? 'End my day' : 'Start my day'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _monthBar() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
          Expanded(
            child: Text(StaffProvider.monthLabel(_month),
                textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          IconButton(onPressed: _isCurrent ? null : () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
        ]),
      );

  // ───────── pay ─────────
  Widget _payCard(MyStaffHome h) {
    final p = h.pay ?? const MyPay();
    final basis = switch (h.payType) {
      'Daily' => '${p.days} day(s) × ${Fmt.money(h.rate, compact: true)}',
      'Hourly' => '${Fmt.qty(p.hours)} h × ${Fmt.money(h.rate, compact: true)}',
      _ => 'Monthly salary · ${p.days} day(s) attended',
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(p.released ? 'Salary paid' : (_isCurrent ? 'Earned so far this month' : 'Salary of the month'),
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          if (p.released)
            _chip('Paid ${Fmt.day(p.paidDate)}', AppTheme.accent)
          else
            _chip('Not released', AppTheme.warning),
        ]),
        const SizedBox(height: 8),
        _row('Gross pay', basis, Fmt.money(p.gross)),
        if (p.incentives > 0) _row('Incentives', '', '+ ${Fmt.money(p.incentives)}', color: AppTheme.success),
        if (p.bonus > 0) _row('Bonus', '', '+ ${Fmt.money(p.bonus)}', color: AppTheme.success),
        _row('Advances', '', '− ${Fmt.money(p.advances)}', color: AppTheme.danger),
        _row('Staff purchases', '', '− ${Fmt.money(p.purchases)}', color: AppTheme.danger),
        const Divider(height: 18),
        Row(children: [
          Expanded(
            child: Text(p.released ? 'Net paid' : (p.net < 0 ? 'You owe the shop' : 'Net to receive'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          Text(Fmt.money(p.net),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: p.net < 0 ? AppTheme.danger : AppTheme.accent)),
        ]),
        if (p.openDays > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${p.openDays} day(s) have no end time, so those hours are not counted yet.',
                style: const TextStyle(fontSize: 12, color: AppTheme.warning, fontWeight: FontWeight.w600)),
          ),
        if (p.released)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => PayslipScreen.open(context, p.releaseId!),
              icon: const Icon(Icons.description_rounded),
              label: const Text('View payslip'),
            ),
          ),
      ]),
    );
  }

  Widget _lastPayout(Payslip s) => Card(
        margin: const EdgeInsets.only(top: 10),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
        child: ListTile(
          leading: const CircleAvatar(
              backgroundColor: Color(0x1A059669), child: Icon(Icons.account_balance_wallet_rounded, color: AppTheme.accent)),
          title: const Text('Last payout', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${StaffProvider.monthLabel(DateTime.tryParse('${s.month}-01') ?? DateTime.now())} · paid ${Fmt.day(s.paidDate)}'),
          trailing: Text(Fmt.money(s.net), style: const TextStyle(fontWeight: FontWeight.w800)),
          onTap: () => PayslipScreen.open(context, s.id),
        ),
      );

  Widget _dayLine(MyDay d) {
    final open = d.end.isEmpty;
    final when = open ? 'In ${d.start} · no end time' : '${d.start} – ${d.end} · ${d.hours.toStringAsFixed(2)} h';
    final extra = [
      if (d.method.isNotEmpty) d.method,
      if (d.shop.isNotEmpty && (_home?.shops.length ?? 0) > 1) d.shop,
    ].join(' · ');
    final fixed = d.corrected ? '\nCorrected by supervisor (you entered ${d.origStart}–${d.origEnd.isEmpty ? 'no end' : d.origEnd})' : '';
    return _line(Fmt.day(d.date), '$when${extra.isNotEmpty ? ' · $extra' : ''}$fixed${d.remarks.isNotEmpty ? '\n${d.remarks}' : ''}',
        warn: open);
  }

  // ───────── small widgets ─────────
  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      );

  Widget _row(String label, String sub, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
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

  Widget _section(String title, IconData icon, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 0, 6),
        child: Row(children: [
          Icon(icon, size: 18, color: AppTheme.primary),
          const SizedBox(width: 6),
          Expanded(child: Text(count > 0 ? '$title ($count)' : title, style: const TextStyle(fontWeight: FontWeight.w800))),
        ]),
      );

  Widget _none() => const Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Text('None', style: TextStyle(color: AppTheme.textMuted)),
      );

  Widget _message(IconData icon, String text, Color color) => Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
        ]),
      );

  Widget _line(String title, String sub, {String? value, VoidCallback? onTap, Widget? trailing, bool warn = false}) => Card(
        margin: const EdgeInsets.only(bottom: 6),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppTheme.border)),
        child: ListTile(
          dense: true,
          onTap: onTap,
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(sub, style: TextStyle(color: warn ? AppTheme.warning : null)),
          trailing: trailing ??
              (value == null
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
                      if (onTap != null) const Icon(Icons.chevron_right_rounded),
                    ])),
        ),
      );
}
