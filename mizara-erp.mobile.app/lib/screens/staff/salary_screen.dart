import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/staff_provider.dart';
import 'staff_forms.dart';
import 'staff_salary_detail_screen.dart';

/// Monthly salary sheet: per staff member gross pay (Fixed salary / Daily days x rate / Hourly hours x rate)
/// minus salary advances minus staff purchases = net to pay. Same data as the web Salary Sheet.
class SalaryScreen extends StatefulWidget {
  const SalaryScreen({super.key});

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> {
  DateTime _month = StaffProvider.monthStart(DateTime.now());
  List<SalaryRow> _rows = [];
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
      _rows = await context.read<StaffProvider>().salarySheet(_month);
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

  /// what: advance / purchase / Incentive / Bonus
  Future<void> _add(String what) async {
    final f = switch (what) {
      'advance' => AdvanceFormScreen.open(context, month: _month),
      'purchase' => StaffPurchaseFormScreen.open(context, month: _month),
      _ => AdditionFormScreen.open(context, month: _month, type: what),
    };
    if (await f == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final gross = _rows.fold<double>(0, (t, r) => t + r.gross);
    final adv = _rows.fold<double>(0, (t, r) => t + r.advances);
    final pur = _rows.fold<double>(0, (t, r) => t + r.purchases);
    final extra = _rows.fold<double>(0, (t, r) => t + r.additions);
    final net = _rows.fold<double>(0, (t, r) => t + r.net);
    final isCurrent = _month.year == DateTime.now().year && _month.month == DateTime.now().month;

    return Scaffold(
      appBar: AppBar(title: const Text('Staff Salary')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet(
          context: context,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.payments_rounded, color: AppTheme.danger),
                title: const Text('Salary advance'),
                subtitle: const Text('Money given before pay day'),
                onTap: () {
                  Navigator.pop(ctx);
                  _add('advance');
                },
              ),
              ListTile(
                leading: const Icon(Icons.shopping_bag_rounded, color: AppTheme.warning),
                title: const Text('Staff purchase'),
                subtitle: const Text('Goods bought in the shop (till bill)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _add('purchase');
                },
              ),
              ListTile(
                leading: const Icon(Icons.trending_up_rounded, color: AppTheme.success),
                title: const Text('Incentive'),
                subtitle: const Text('Added to the salary, e.g. sales target reached'),
                onTap: () {
                  Navigator.pop(ctx);
                  _add('Incentive');
                },
              ),
              ListTile(
                leading: const Icon(Icons.card_giftcard_rounded, color: AppTheme.success),
                title: const Text('Bonus'),
                subtitle: const Text('Added to the salary, e.g. festival bonus'),
                onTap: () {
                  Navigator.pop(ctx);
                  _add('Bonus');
                },
              ),
              const SizedBox(height: 8),
            ]),
          ),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          Material(
            color: AppTheme.surface,
            child: Row(children: [
              IconButton(icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _shift(-1)),
              Expanded(
                child: Text(StaffProvider.monthLabel(_month),
                    textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              IconButton(icon: const Icon(Icons.chevron_right_rounded), onPressed: isCurrent ? null : () => _shift(1)),
            ]),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
                          )
                        else ...[
                          _totals(gross, adv, pur, net, extra),
                          const SizedBox(height: 6),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                            child: Text(
                              'Fixed = monthly salary · Daily = days × rate · Hourly = hours × rate (from attendance)',
                              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                          ),
                          if (_rows.isEmpty)
                            const Padding(padding: EdgeInsets.all(24), child: Text('No staff for this month.', textAlign: TextAlign.center)),
                          ..._rows.map(_card),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _totals(double gross, double adv, double pur, double net, double extra) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [AppTheme.primaryDark, AppTheme.primary]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('NET SALARY TO PAY', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Fmt.money(net), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 16, runSpacing: 6, children: [
            _mini('Gross', Fmt.money(gross, compact: true)),
            if (extra > 0) _mini('Incentive & bonus', '+ ${Fmt.money(extra, compact: true)}'),
            _mini('Advances', '− ${Fmt.money(adv, compact: true)}'),
            _mini('Purchases', '− ${Fmt.money(pur, compact: true)}'),
          ]),
        ]),
      );

  Widget _mini(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ]);

  Widget _card(SalaryRow r) {
    final basis = switch (r.payType) {
      'Daily' => '${r.days} day(s) × ${Fmt.money(r.rate, compact: true)}',
      'Hourly' => '${Fmt.qty(r.hours)} h × ${Fmt.money(r.rate, compact: true)}',
      _ => 'Monthly ${Fmt.money(r.rate, compact: true)} · ${r.days} day(s)',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final changed = await Navigator.push<bool>(
                context, MaterialPageRoute(builder: (_) => StaffSalaryDetailScreen(row: r, month: _month)));
            if (changed == true) _load();
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text('${r.payType} · $basis', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  if (r.additions > 0)
                    Text(
                      '${r.incentives > 0 ? 'Incentive +${Fmt.money(r.incentives, compact: true)}' : ''}'
                      '${r.incentives > 0 && r.bonus > 0 ? ' · ' : ''}'
                      '${r.bonus > 0 ? 'Bonus +${Fmt.money(r.bonus, compact: true)}' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.success),
                    ),
                  if (r.deductions > 0)
                    Text(
                      'Gross ${Fmt.money(r.gross, compact: true)}'
                      '${r.advances > 0 ? ' · adv −${Fmt.money(r.advances, compact: true)}' : ''}'
                      '${r.purchases > 0 ? ' · purch −${Fmt.money(r.purchases, compact: true)}' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.danger),
                    ),
                  if (r.openDays > 0)
                    Text('${r.openDays} day(s) without end time',
                        style: const TextStyle(fontSize: 12, color: AppTheme.warning, fontWeight: FontWeight.w600)),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(Fmt.money(r.net, compact: true),
                    style: TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16, color: r.net < 0 ? AppTheme.danger : AppTheme.textPrimary)),
                Text(r.net < 0 ? 'owes the shop' : 'net', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              ]),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
            ]),
          ),
        ),
      ),
    );
  }
}
