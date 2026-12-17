import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../widgets/kpi.dart';

/// What to tell the buyer, worked out from the "itemDetail" suppliers set (8).
/// The server ranks suppliers by the cost per base unit on their latest bill (ties: bought more recently).
class SupplierAdvice {
  final QbizoRow best;
  final QbizoRow? latest; // the supplier bought from most recently
  final List<String> sameAsBest; // other suppliers with the same lowest price

  SupplierAdvice._(this.best, this.latest, this.sameAsBest);

  /// null when there is nothing to compare (fewer than two suppliers).
  static SupplierAdvice? from(List<QbizoRow> suppliers) {
    if (suppliers.length < 2) return null;
    final sorted = [...suppliers]..sort((a, b) => Fmt.toInt(a['price_rank']).compareTo(Fmt.toInt(b['price_rank'])));
    final best = sorted.first;
    final bestRate = Fmt.toDouble(best['last_rate']);
    QbizoRow? latest;
    for (final s in sorted) {
      if (Fmt.toInt(s['latest']) == 1) latest = s;
    }
    final same = sorted
        .skip(1)
        .where((s) => Fmt.toDouble(s['last_rate']) == bestRate)
        .map((s) => Fmt.str(s['supplier']))
        .toList();
    return SupplierAdvice._(best, latest, same);
  }

  /// Saving per unit if the next order goes to [best] instead of the latest supplier (0 when they are the same price).
  double get savingPerUnit {
    final l = latest;
    if (l == null) return 0;
    final d = Fmt.toDouble(l['last_rate']) - Fmt.toDouble(best['last_rate']);
    return d > 0 ? d : 0;
  }

  double get savingPct {
    final l = latest;
    final r = l == null ? 0.0 : Fmt.toDouble(l['last_rate']);
    return r > 0 ? savingPerUnit * 100 / r : 0;
  }
}

/// "SUPPLIERS & PRICES": every supplier side by side, the suggested one first, then the latest purchases.
class SupplierCompare extends StatelessWidget {
  final List<QbizoRow> suppliers;
  final List<QbizoRow> purchases;
  final String unit;
  final double sold30; // base units sold in the last 30 days, for "saves about ₹x a month"

  const SupplierCompare({
    super.key,
    required this.suppliers,
    required this.purchases,
    required this.unit,
    this.sold30 = 0,
  });

  @override
  Widget build(BuildContext context) {
    final advice = SupplierAdvice.from(suppliers);
    if (advice == null) return const SizedBox();
    final per = unit.isEmpty ? '' : ' / $unit';
    final sorted = [...suppliers]..sort((a, b) => Fmt.toInt(a['price_rank']).compareTo(Fmt.toInt(b['price_rank'])));

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KpiHeader('SUPPLIERS & PRICES (${suppliers.length})'),
            _suggestion(advice, per),
            const SizedBox(height: 12),
            for (final s in sorted) _supplierCard(context, s, per),
            if (purchases.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('PURCHASE HISTORY',
                  style: TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1, color: AppTheme.textSecondary)),
              const SizedBox(height: 8),
              for (final p in purchases) _purchaseRow(p, advice),
            ],
            const Text('Rate = cost per base unit on the bill, after discount. Suggested = lowest price on each '
                'supplier\'s latest bill.',
                style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
          ],
        ),
      ),
    );
  }

  Widget _suggestion(SupplierAdvice a, String per) {
    final best = a.best;
    final latest = a.latest;
    final lines = <String>[
      'Lowest price: ${Fmt.money(best['last_rate'])}$per'
          '${best['last_purchase'] != null ? ' (bill of ${Fmt.day(best['last_purchase'])})' : ''}.',
      if (a.sameAsBest.isNotEmpty) 'Same price from ${a.sameAsBest.join(', ')}; ${Fmt.str(best['supplier'])} was more recent.',
      if (a.savingPerUnit > 0 && latest != null)
        'You last bought from ${Fmt.str(latest['supplier'])} at ${Fmt.money(latest['last_rate'])}$per — '
            'saves ${Fmt.money(a.savingPerUnit)}$per (${Fmt.qty(a.savingPct)}%)'
            '${sold30 > 0 ? ', about ${Fmt.money(a.savingPerUnit * sold30)} a month at the current sales' : ''}.'
      else if (latest != null && Fmt.toInt(latest['supplier_id']) == Fmt.toInt(best['supplier_id']))
        'This is also the supplier you bought from last.',
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.success.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.success.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.recommend_rounded, color: AppTheme.success, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Suggested supplier',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textSecondary)),
                Text(Fmt.str(best['supplier']),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                const SizedBox(height: 4),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(l, style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _supplierCard(BuildContext context, QbizoRow s, String per) {
    final suggested = Fmt.toInt(s['suggested']) == 1;
    final latest = Fmt.toInt(s['latest']) == 1;
    final above = Fmt.toDouble(s['above_best']);
    final phone = Fmt.str(s['phone']);
    final purchases = Fmt.toInt(s['purchases']);
    final minR = Fmt.toDouble(s['min_rate']);
    final maxR = Fmt.toDouble(s['max_rate']);
    final color = suggested ? AppTheme.success : (above > 0 ? AppTheme.danger : AppTheme.textSecondary);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: suggested ? AppTheme.success : AppTheme.border, width: suggested ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Fmt.str(s['supplier']),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (suggested) _chip('Suggested', AppTheme.success),
                      if (latest) _chip('Bought last', AppTheme.info),
                      if (above > 0)
                        _chip('+${Fmt.money(above)} (${Fmt.qty(s['above_best_pct'])}%)', AppTheme.danger),
                    ]),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Fmt.money(s['last_rate']),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
                  Text('latest$per', style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              'Last bill ${Fmt.day(s['last_purchase'])}',
              '$purchases ${purchases == 1 ? 'bill' : 'bills'}',
              'bought ${Fmt.qty(s['qty'])}${unit.isEmpty ? '' : ' $unit'}',
              if (purchases > 1) 'avg ${Fmt.money(s['avg_rate'])}',
              if (purchases > 1 && minR != maxR) 'range ${Fmt.money(minR)}–${Fmt.money(maxR)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
          ),
          if (phone.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), ''))),
                icon: const Icon(Icons.call_rounded, size: 16),
                label: Text(phone),
              ),
            ),
        ],
      ),
    );
  }

  Widget _purchaseRow(QbizoRow p, SupplierAdvice a) {
    final isBest = Fmt.toInt(p['supplier_id']) == Fmt.toInt(a.best['supplier_id']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Fmt.str(p['supplier']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isBest ? AppTheme.success : AppTheme.textPrimary)),
                Text('${Fmt.day(p['date'])}${Fmt.str(p['no']).isEmpty ? '' : ' · bill #${Fmt.str(p['no'])}'}',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${Fmt.qty(p['qty'])} × ${Fmt.money(p['rate'])}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              Text(Fmt.money(p['amount']), style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
      );
}
