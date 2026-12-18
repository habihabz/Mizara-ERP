import 'package:flutter/material.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../staff/bill_screen.dart';

/// Latest till bills of today and yesterday (Qbizo report "recentBills"), 10 at a time with "Show more".
/// Tap a bill to see its items. Not tied to the chosen period.
class RecentBills extends StatefulWidget {
  const RecentBills({super.key});

  @override
  State<RecentBills> createState() => _RecentBillsState();
}

class _RecentBillsState extends State<RecentBills> {
  static const int _step = 10;
  int _limit = _step;
  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];
  int _count = 0;
  double _total = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (more) _limit = (_limit + _step).clamp(_step, 200);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sets = await QbizoApi.report('recentBills', {'days': 2, 'limit': _limit});
      if (!mounted) return;
      final head = sets.length > 1 && sets[1].isNotEmpty ? sets[1].first : const <String, dynamic>{};
      setState(() {
        _rows = sets.isEmpty ? [] : sets.first;
        _count = Fmt.toInt(head['bills']);
        _total = Fmt.toDouble(head['total']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is QbizoNoAccess ? 'No access to the till bills' : e.toString();
        _loading = false;
      });
    }
  }

  String _when(QbizoRow b) {
    final d = Fmt.date(b['date']);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = d == null
        ? Fmt.str(b['date'])
        : DateTime(d.year, d.month, d.day) == today
            ? 'Today'
            : DateTime(d.year, d.month, d.day) == today.subtract(const Duration(days: 1))
                ? 'Yesterday'
                : Fmt.day(b['date']);
    return '$day ${_time(Fmt.str(b['time']))}';
  }

  String _time(String hhmm) {
    final p = hhmm.split(':');
    if (p.length < 2) return hhmm;
    final h = int.tryParse(p[0]) ?? 0;
    return '${h % 12 == 0 ? 12 : h % 12}:${p[1]} ${h < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: AppTheme.textMuted),
          const SizedBox(width: 8),
          Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary))),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ]),
      );
    }
    if (_loading && _rows.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Today & yesterday · $_count bills · ${Fmt.money(_total)}',
          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      if (_rows.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No bills today or yesterday', style: TextStyle(color: AppTheme.textMuted))),
      ..._rows.map(_tile),
      if (_rows.length < _count)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: OutlinedButton.icon(
            onPressed: _loading ? null : () => _load(more: true),
            icon: _loading
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.expand_more_rounded),
            label: Text('Show more (${_rows.length} of $_count)'),
          ),
        ),
    ]);
  }

  Widget _tile(QbizoRow b) {
    final customer = [Fmt.str(b['customer']), Fmt.str(b['mobile'])].where((x) => x.isNotEmpty).join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => BillScreen.open(context, id: Fmt.toInt(b['id'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppTheme.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.receipt_long_rounded, size: 20, color: AppTheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Bill ${Fmt.str(b['bill_no'])}  ·  ${_when(b)}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 2),
              Text(
                [
                  '${Fmt.qty(b['qty'])} pcs',
                  if (Fmt.str(b['paid_by']).isNotEmpty) Fmt.str(b['paid_by']),
                  if (customer.isNotEmpty) customer,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Text(Fmt.money(b['total']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
        ]),
      ),
    );
  }
}
