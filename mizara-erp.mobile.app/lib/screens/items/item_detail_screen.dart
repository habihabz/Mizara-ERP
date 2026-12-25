import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/items_provider.dart';
import '../../widgets/kpi.dart';
import 'item_photos_screen.dart' show ItemPhotoStrip;
import 'items_screen.dart' show stockColor;
import 'supplier_compare.dart';

/// Everything about one shop item (Qbizo "itemDetail"): stock, prices, suppliers compared, batches, barcodes, sales, movements.
class ItemDetailScreen extends StatefulWidget {
  final int itemId;
  final String title;
  const ItemDetailScreen({super.key, required this.itemId, required this.title});

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  List<List<QbizoRow>>? _sets;
  String? _error;
  bool _loading = true;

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
      final sets = await ItemsProvider.detail(widget.itemId);
      if (!mounted) return;
      setState(() => _sets = sets);
    } on QbizoNoAccess {
      _error = 'Your role cannot open shop items (needs the "Qbizo Reports" menu).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  List<QbizoRow> _set(int i) => (_sets != null && _sets!.length > i) ? _sets![i] : const [];

  @override
  Widget build(BuildContext context) {
    final item = _set(0).isEmpty ? null : _set(0).first;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(item == null ? widget.title : Fmt.str(item['code']), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (_loading && _sets == null)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (item == null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(_error ?? 'This item was not found in the shop till.',
                    textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
              )
            else
              ..._content(item),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(QbizoRow it) {
    final unit = Fmt.str(it['unit']);
    final u = unit.isEmpty ? '' : ' $unit';
    final stock = Fmt.toDouble(it['stock']);
    final color = stockColor(it);
    final warehouses = _set(1);
    final batches = _set(2);
    final prices = _set(3);
    final barcodes = _set(4);
    final monthly = _set(5);
    final moves = _set(6);
    final suppliers = _set(7);
    final purchases = _set(8);
    final flags = [
      if (Fmt.toInt(it['is_active']) == 0) 'Inactive',
      if (Fmt.toInt(it['disabled']) == 1) 'Disabled',
      if (Fmt.toInt(it['hide_in_pos']) == 1) 'Hidden at the till',
    ];
    final batchCodes = {
      for (final b in batches) ...[Fmt.str(b['ean']), Fmt.str(b['system_barcode'])],
    }.where((c) => c.isNotEmpty).toSet();
    final allCodes = {...barcodes.map((b) => Fmt.str(b['barcode'])), ...batchCodes}.where((c) => c.isNotEmpty).toList();

    return [
      if (_error != null) ...[_banner(_error!), const SizedBox(height: 10)],

      // ── name and descriptions ──
      Text(Fmt.str(it['item']).trim(),
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
      const SizedBox(height: 4),
      Text(
        [Fmt.str(it['code']), Fmt.str(it['category']), Fmt.str(it['item_group'])]
            .where((s) => s.trim().isNotEmpty)
            .toSet()
            .join(' · '),
        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
      ),
      for (final k in ['description', 'description1', 'description2'])
        if (Fmt.str(it[k]).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(Fmt.str(it[k]), style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary)),
          ),
      if (flags.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final f in flags) _chip(f, AppTheme.danger)]),
      ],
      const SizedBox(height: 16),

      // ── photos (ERP product photos + shop images; add / take more) ──
      ItemPhotoStrip(
        key: ValueKey('photos-${widget.itemId}'),
        item: {
          'item_id': widget.itemId,
          'code': it['code'],
          'item': it['item'],
          'category': it['category'],
          'stock': it['stock'],
          'sell_price': it['sell_price'],
          'barcode': allCodes.isEmpty ? '' : allCodes.first,
        },
      ),

      // ── stock ──
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('In stock', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('${Fmt.qty(stock)}$u',
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: color)),
                  ),
                  Text(
                    [
                      if (Fmt.toDouble(it['damage']) > 0) '${Fmt.qty(it['damage'])} damaged',
                      if (Fmt.toDouble(it['reorder_level']) > 0) 're-order at ${Fmt.qty(it['reorder_level'])}',
                      if (it['days_cover'] != null) 'about ${Fmt.qty(it['days_cover'])} days of sales',
                    ].join(' · ').ifEmpty(stock <= 0 ? 'Out of stock' : 'unit: ${Fmt.str(it['unit_name']).ifEmpty(unit)}'),
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('Stock value', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                Text(Fmt.money(it['stock_value'], compact: true),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                Text('cost ${Fmt.money(it['stock_cost'], compact: true)}',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),

      // ── prices and sales ──
      KpiGrid([
        KpiCard('Selling price', Fmt.money(it['sell_price']),
            it['mrp'] == null ? 'per$u'.trim() : 'MRP ${Fmt.money(it['mrp'])}', Icons.sell_rounded, AppTheme.primary),
        KpiCard('Purchase price', Fmt.money(it['purchase_price']),
            it['gp_pct'] == null ? 'margin –' : 'margin ${Fmt.qty(it['gp_pct'])}%', Icons.shopping_cart_rounded,
            AppTheme.accent),
        KpiCard('Sold, last 30 days', '${Fmt.qty(it['sold30'])}$u', '90 days: ${Fmt.qty(it['sold90'])}',
            Icons.trending_up_rounded, AppTheme.info),
        KpiCard('Last sold', _when(it['last_sale']), 'all time ${Fmt.qty(it['sold_total'])}$u', Icons.history_rounded,
            AppTheme.textSecondary),
      ]),

      // ── last purchase ──
      if (it['last_purchase'] != null)
        _section('LAST PURCHASE', [
          _kv('Date', Fmt.day(it['last_purchase'])),
          if (Fmt.str(it['supplier']).isNotEmpty) _kv('Supplier', Fmt.str(it['supplier'])),
          _kv('Quantity', '${Fmt.qty(it['last_purchase_qty'])}$u'),
          _kv('Rate', '${Fmt.money(it['last_purchase_rate'])} per$u'.trim()),
          if (Fmt.str(it['last_purchase_no']).isNotEmpty) _kv('Invoice no.', Fmt.str(it['last_purchase_no'])),
          _kv('Bought in total', '${Fmt.qty(it['purchased_total'])}$u'),
        ]),

      // ── every supplier compared, suggested one first ──
      SupplierCompare(suppliers: suppliers, purchases: purchases, unit: unit, sold30: Fmt.toDouble(it['sold30'])),

      // ── stock per warehouse ──
      if (warehouses.length > 1 || (warehouses.isNotEmpty && Fmt.str(warehouses.first['warehouse']) != 'Primary'))
        _section('STOCK BY WAREHOUSE', [
          for (final w in warehouses) _kv(Fmt.str(w['warehouse']), '${Fmt.qty(w['stock'])}$u'),
        ]),

      // ── prices per unit ──
      if (prices.length > 1)
        _section('PRICES', [
          for (final p in prices)
            _kv(
              '${Fmt.str(p['unit'])}${prices.map((x) => x['price_list']).toSet().length > 1 ? ' · ${Fmt.str(p['price_list'])}' : ''}',
              [
                Fmt.money(p['sell_price']),
                if (p['mrp'] != null) 'MRP ${Fmt.money(p['mrp'])}',
                if (p['discount_pct'] != null) '${Fmt.qty(p['discount_pct'])}% off',
              ].join(' · '),
            ),
        ]),

      // ── batches ──
      if (batches.length > 1 || batches.any((b) => b['expiry'] != null || Fmt.str(b['batch_no']).isNotEmpty))
        _section('BATCHES', [
          for (final b in batches)
            _kv(
              [
                Fmt.str(b['batch_no']).ifEmpty('Batch ${Fmt.str(b['batch_id'])}'),
                if (b['expiry'] != null) 'exp. ${Fmt.day(b['expiry'])}',
              ].join(' · '),
              '${Fmt.qty(b['stock'])}$u · ${Fmt.money(b['sell_price'])}',
            ),
        ]),

      // ── codes ──
      _section('CODES', [
        if (allCodes.isNotEmpty) _kv('Barcodes', allCodes.join('\n')),
        if (Fmt.str(it['hsn']).isNotEmpty) _kv('HSN', Fmt.str(it['hsn'])),
        if (Fmt.str(it['alias']).isNotEmpty) _kv('Alias', Fmt.str(it['alias'])),
        if (Fmt.str(it['part_no']).isNotEmpty) _kv('Part no.', Fmt.str(it['part_no'])),
        if (Fmt.str(it['mfr_code']).isNotEmpty) _kv('Maker code', Fmt.str(it['mfr_code'])),
        if (Fmt.str(it['created']).isNotEmpty) _kv('Added', Fmt.day(it['created'])),
      ]),

      // ── sales per month ──
      if (monthly.isNotEmpty)
        _section('SALES BY MONTH', [
          for (final m in monthly)
            _kv(
              _month(m['month']),
              '${Fmt.money(m['sales'], compact: true)} · qty ${Fmt.qty(m['qty'])} · ${Fmt.toInt(m['bills'])} bills',
            ),
        ], note: 'Quantity as billed (packs count as packs).'),

      // ── latest movements ──
      if (moves.isNotEmpty)
        _section('LATEST STOCK MOVEMENTS', [
          for (final m in moves) _move(m, unit),
        ]),
    ];
  }

  // ── helpers ──
  static String _when(dynamic v) {
    final d = Fmt.date(v);
    if (d == null) return 'Never';
    final days = DateTime.now().difference(DateTime(d.year, d.month, d.day)).inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return '$days days ago';
  }

  static String _month(dynamic v) {
    final d = DateTime.tryParse('${Fmt.str(v)}-01');
    return d == null ? Fmt.str(v) : DateFormat('MMM yyyy').format(d);
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      );

  Widget _section(String title, List<Widget> rows, {String? note}) {
    if (rows.isEmpty) return const SizedBox();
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KpiHeader(title),
            ...rows,
            if (note != null) Text(note, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: Text(k, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 7,
              child: SelectableText(v,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
            ),
          ],
        ),
      );

  Widget _move(QbizoRow m, String unit) {
    final q = Fmt.toDouble(m['qty']);
    final inward = q >= 0;
    final type = Fmt.str(m['type']).replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(inward ? Icons.south_west_rounded : Icons.north_east_rounded,
              size: 16, color: inward ? AppTheme.success : AppTheme.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$type${Fmt.str(m['no']).isEmpty ? '' : ' #${Fmt.str(m['no'])}'}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                Text(
                  [
                    _stamp(m['date']),
                    if (Fmt.str(m['party']).isNotEmpty) Fmt.str(m['party']),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
          Text('${inward ? '+' : '−'}${Fmt.qty(q.abs())} $unit'.trim(),
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: inward ? AppTheme.success : AppTheme.danger)),
        ],
      ),
    );
  }

  static String _stamp(dynamic v) {
    final d = Fmt.date(v);
    return d == null ? Fmt.str(v) : DateFormat('dd MMM yyyy, hh:mm a').format(d);
  }

  Widget _banner(String text) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppTheme.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary)),
      );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
