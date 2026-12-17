import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/items_provider.dart';
import 'item_detail_screen.dart';
import 'scan_screen.dart';

/// Items tab: find shop items (Qbizo) by name, code, description or barcode; tap one for all details and stock.
class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key});

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    setState(() {}); // clear button
    _debounce?.cancel();
    final t = text.trim();
    // search while typing from 2 characters; Enter searches any text at once
    if (t.isEmpty || t.length >= 2) {
      _debounce = Timer(const Duration(milliseconds: 400), () => context.read<ItemsProvider>().search(t));
    }
  }

  void _submit(String text) {
    _debounce?.cancel();
    context.read<ItemsProvider>().search(text);
  }

  /// Scan a barcode: fill the search; an exact code / barcode match opens that item straight away.
  Future<void> _scan() async {
    final code = await ScanScreen.open(context);
    if (!mounted || code == null || code.isEmpty) return;
    _debounce?.cancel();
    _ctrl.text = code;
    setState(() {});
    final items = context.read<ItemsProvider>();
    await items.search(code);
    if (!mounted || items.query != code) return;
    final exact = items.results.where((r) => Fmt.toInt(r['match_rank']) == 0).toList();
    if (exact.length == 1) {
      openItem(context, exact.first);
    } else if (items.results.isEmpty && items.error == null && !items.noAccess) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No item has the barcode $code')));
    }
  }

  void _clear() {
    _debounce?.cancel();
    _ctrl.clear();
    context.read<ItemsProvider>().search('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<ItemsProvider>();

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Items & Stock'),
        actions: [
          IconButton(
            tooltip: 'Scan a barcode',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _scan,
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: TextField(
              controller: _ctrl,
              onChanged: _onChanged,
              onSubmitted: _submit,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'Name, code, description or barcode',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _ctrl.text.isEmpty
                    ? IconButton(icon: const Icon(Icons.qr_code_scanner_rounded), tooltip: 'Scan a barcode', onPressed: _scan)
                    : IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Clear', onPressed: _clear),
                isDense: true,
                filled: true,
                fillColor: AppTheme.surfaceMuted,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          if (items.isLoading) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: _body(items)),
        ],
      ),
    );
  }

  Widget _body(ItemsProvider items) {
    if (items.noAccess) {
      return const _Message(Icons.lock_outline_rounded,
          'Items come from the shop till (Qbizo). Ask an admin to give your role the "Qbizo Reports" menu.');
    }
    if (items.error != null && items.results.isEmpty) {
      return _Message(Icons.cloud_off_rounded, items.error!);
    }
    if (items.query.isEmpty) {
      return const _Message(Icons.inventory_2_outlined,
          'Search by item name, code (e.g. C-2508), description or barcode, or tap the scanner to read a barcode with the camera.\nSeveral words: every word must match, in any order.');
    }
    if (items.results.isEmpty) {
      return items.isLoading ? const SizedBox() : _Message(Icons.search_off_rounded, 'No item matches "${items.query}".');
    }

    final rows = items.results;
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: rows.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        if (i == rows.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              items.mayHaveMore
                  ? 'Showing the first ${rows.length} matches. Type more to narrow it down.'
                  : '${rows.length} item${rows.length == 1 ? '' : 's'}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          );
        }
        return _ItemTile(rows[i]);
      },
    );
  }
}

/// Opens the full details of a search result.
void openItem(BuildContext context, QbizoRow r) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(r['item_id']), title: Fmt.str(r['item']))),
    );

/// Stock colour: none → red, at / below re-order level → amber, otherwise green.
Color stockColor(QbizoRow r) {
  final stock = Fmt.toDouble(r['stock']);
  final reorder = Fmt.toDouble(r['reorder_level']);
  if (stock <= 0) return AppTheme.danger;
  if (reorder > 0 && stock <= reorder) return AppTheme.warning;
  return AppTheme.success;
}

class _ItemTile extends StatelessWidget {
  final QbizoRow r;
  const _ItemTile(this.r);

  @override
  Widget build(BuildContext context) {
    final color = stockColor(r);
    final unit = Fmt.str(r['unit']);
    final damage = Fmt.toDouble(r['damage']);
    final desc = Fmt.str(r['description']);
    final group = [Fmt.str(r['category']), Fmt.str(r['item_group'])].where((s) => s.trim().isNotEmpty).toSet().join(' › ');

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openItem(context, r),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(Fmt.str(r['item']).trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                  const SizedBox(height: 3),
                  Text(
                    [Fmt.str(r['code']), if (group.isNotEmpty) group].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(desc,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(Fmt.money(r['sell_price'], compact: true),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Text('${Fmt.qty(r['stock'])} ${unit.isEmpty ? '' : unit}'.trim(),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
                ),
                if (damage > 0) ...[
                  const SizedBox(height: 3),
                  Text('+${Fmt.qty(damage)} damaged', style: const TextStyle(fontSize: 10, color: AppTheme.danger)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Message(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 42, color: AppTheme.textMuted),
            const SizedBox(height: 12),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.4)),
          ]),
        ),
      );
}
