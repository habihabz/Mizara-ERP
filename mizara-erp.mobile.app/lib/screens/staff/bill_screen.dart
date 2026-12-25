import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../items/item_detail_screen.dart';
import '../../providers/auth_provider.dart';

/// A till (Qbizo) bill with its lines, by Qbizo id or printed bill number (report "bill": 1 header, 2 lines).
/// Shows cost and GP: per line cost (line total − profit), unit cost, GP, margin and GP after its share of the bill
/// discount; for the bill: items total, bill discount (incl. round-off), cost, GP before and after the discount.
class BillScreen extends StatefulWidget {
  final int? id;
  final String no;
  const BillScreen({super.key, this.id, this.no = ''});

  static Future<void> open(BuildContext context, {int? id, String no = ''}) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => BillScreen(id: id, no: no),
    ),
  );

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  /// A line opens its item only for users with the Items screen (staff without it just read the bill).
  bool _canOpen(QbizoRow l) => Fmt.toInt(l['item_id']) > 0 && context.read<AuthProvider>().can('items');
  QbizoRow? _bill;
  List<QbizoRow> _lines = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sets = await QbizoApi.report('bill', (widget.id ?? 0) > 0 ? {'id': widget.id} : {'no': widget.no});
      _bill = sets.isNotEmpty && sets[0].isNotEmpty ? sets[0].first : null;
      _lines = sets.length > 1 ? sets[1] : [];
      if (_bill == null) _error = 'Bill ${widget.no} was not found in the till.';
    } on QbizoNoAccess {
      _error = 'Your role cannot open till reports.';
    } on QbizoSignedOut {
      _error = 'Please sign in again.';
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = _bill;
    return Scaffold(
      appBar: AppBar(title: Text('Bill ${b?['bill_no'] ?? widget.no}')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.danger),
                ),
              ),
            if (b != null && !_loading) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${Fmt.day(b['date'])} · ${Fmt.str(b['time'])}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          Fmt.money(b['total']),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: AppTheme.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        '${Fmt.toInt(b['lines'])} item(s) · qty ${Fmt.qty(b['qty'])}',
                        if (Fmt.str(b['paid_by']).isNotEmpty) 'Paid: ${b['paid_by']}',
                        if (Fmt.str(b['customer']).isNotEmpty || Fmt.str(b['mobile']).isNotEmpty)
                          '${Fmt.str(b['customer'])} ${Fmt.str(b['mobile'])}'.trim(),
                      ].join('\n'),
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // tap a line: that item's stock, photos, purchases and suppliers
              ..._lines.map(
                (l) => InkWell(
                  onTap: _canOpen(l)
                      ? () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ItemDetailScreen(itemId: Fmt.toInt(l['item_id']), title: Fmt.str(l['item'])),
                          ),
                        )
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: AppTheme.border)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(Fmt.str(l['item']), style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(
                                '${Fmt.qty(l['qty'])} × ${Fmt.money(l['price'])}'
                                '${Fmt.toDouble(l['discount']) > 0 ? ' · disc ${Fmt.money(l['discount'])}' : ''}'
                                '${Fmt.str(l['code']).isNotEmpty ? ' · ${l['code']}' : ''}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                              if (l['cost'] != null) ...[
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 2,
                                  children: [
                                    _tag(
                                      'Cost ${Fmt.money(l['unit_cost'])}/pc · ${Fmt.money(l['cost'])}',
                                      AppTheme.textSecondary,
                                    ),
                                    _tag(
                                      'Margin ${Fmt.money(l['gp'])} · GP ${_pct(l['gp_pct'])}',
                                      _gpColor(l['gp_pct']),
                                    ),
                                    if (Fmt.toDouble(l['bill_disc_share']).abs() >= 0.01)
                                      _tag(
                                        'after disc ${Fmt.money(l['gp_after'])} · GP ${_pct(_afterPct(l))}',
                                        Fmt.toDouble(l['gp_after']) < 0 ? AppTheme.danger : AppTheme.primary,
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        Text(Fmt.money(l['total']), style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (_canOpen(l)) const Icon(Icons.chevron_right, size: 18, color: AppTheme.textMuted),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (b['line_sales'] != null) ...[
                _sum('Items total', Fmt.money(b['line_sales'])),
                if (Fmt.toDouble(b['bill_discount']).abs() >= 0.01)
                  _sum('Bill discount', '− ${Fmt.money(b['bill_discount'])}'),
              ] else if (Fmt.toDouble(b['discount']) > 0)
                _sum('Discount', '− ${Fmt.money(b['discount'])}'),
              if (Fmt.toDouble(b['tax']) > 0) _sum('Tax (included)', Fmt.money(b['tax'])),
              _sum('Bill total', Fmt.money(b['total']), bold: true),
              if (b['cost'] != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    children: [
                      _sum('Total cost', Fmt.money(b['cost'])),
                      _sum('Margin before discount', Fmt.money(b['gp_before'])),
                      _sum('Margin after discount', Fmt.money(b['gp'])),
                      _sum(
                        'GP % before discount',
                        _pct(
                          Fmt.toDouble(b['line_sales']) != 0
                              ? Fmt.toDouble(b['gp_before']) * 100 / Fmt.toDouble(b['line_sales'])
                              : null,
                        ),
                      ),
                      _sum('GP % after discount', _pct(b['gp_pct']), bold: true),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// GP % of a line after its share of the bill discount.
  double? _afterPct(QbizoRow l) {
    final net = Fmt.toDouble(l['total']) - Fmt.toDouble(l['bill_disc_share']);
    return net == 0 ? null : Fmt.toDouble(l['gp_after']) * 100 / net;
  }

  String _pct(dynamic v) => v == null ? '–' : '${Fmt.toDouble(v).toStringAsFixed(1)}%';

  Color _gpColor(dynamic v) {
    if (v == null) return AppTheme.textSecondary;
    final p = Fmt.toDouble(v);
    return p < 0
        ? AppTheme.danger
        : p < 20
        ? const Color(0xFFB45309)
        : AppTheme.primary;
  }

  Widget _tag(String text, Color color) => Text(
    text,
    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
  );

  Widget _sum(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
        ),
        Text(
          value,
          style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: bold ? 16 : 14),
        ),
      ],
    ),
  );
}
