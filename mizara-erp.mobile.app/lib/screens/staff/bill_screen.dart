import 'package:flutter/material.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

/// A till (Qbizo) bill with its lines, by Qbizo id or printed bill number (report "bill": 1 header, 2 lines).
class BillScreen extends StatefulWidget {
  final int? id;
  final String no;
  const BillScreen({super.key, this.id, this.no = ''});

  static Future<void> open(BuildContext context, {int? id, String no = ''}) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => BillScreen(id: id, no: no)));

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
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
            if (_loading) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            if (_error != null)
              Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger))),
            if (b != null && !_loading) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppTheme.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${Fmt.day(b['date'])} · ${Fmt.str(b['time'])}', style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text(Fmt.money(b['total']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: AppTheme.primary)),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    [
                      '${Fmt.toInt(b['lines'])} item(s) · qty ${Fmt.qty(b['qty'])}',
                      if (Fmt.str(b['paid_by']).isNotEmpty) 'Paid: ${b['paid_by']}',
                      if (Fmt.str(b['customer']).isNotEmpty || Fmt.str(b['mobile']).isNotEmpty) '${Fmt.str(b['customer'])} ${Fmt.str(b['mobile'])}'.trim(),
                    ].join('\n'),
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ]),
              ),
              const SizedBox(height: 10),
              ..._lines.map((l) => Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(Fmt.str(l['item']), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(
                            '${Fmt.qty(l['qty'])} × ${Fmt.money(l['price'])}'
                            '${Fmt.toDouble(l['discount']) > 0 ? ' · disc ${Fmt.money(l['discount'])}' : ''}'
                            '${Fmt.str(l['code']).isNotEmpty ? ' · ${l['code']}' : ''}',
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                        ]),
                      ),
                      Text(Fmt.money(l['total']), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  )),
              const SizedBox(height: 8),
              if (Fmt.toDouble(b['discount']) > 0) _sum('Discount', '− ${Fmt.money(b['discount'])}'),
              if (Fmt.toDouble(b['tax']) > 0) _sum('Tax', Fmt.money(b['tax'])),
              _sum('Bill total', Fmt.money(b['total']), bold: true),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sum(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
          Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: bold ? 16 : 14)),
        ]),
      );
}
