import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../models/purchase_model.dart';
import '../../providers/purchase_provider.dart';
import 'purchase_form_screen.dart';

/// Purchase entries (Purchase Money): money taken to buy stock, bills paid, balance still out.
class PurchaseListScreen extends StatefulWidget {
  /// Shown as a bottom-nav tab (no back button) or pushed on its own.
  final bool embedded;
  const PurchaseListScreen({super.key, this.embedded = true});

  @override
  State<PurchaseListScreen> createState() => _PurchaseListScreenState();
}

class _PurchaseListScreenState extends State<PurchaseListScreen> {
  static const _filters = {'Open': 'Open', 'Unposted': 'Not posted', 'Settled': 'Settled', '': 'All'};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = context.read<PurchaseProvider>();
      p.load();
      p.loadLookups();
    });
  }

  Future<void> _open([PurchaseEntry? entry]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PurchaseFormScreen(entryId: entry?.id ?? 0)),
    );
    if (saved == true && mounted) context.read<PurchaseProvider>().load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PurchaseProvider>();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('Purchase Entry'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.textPrimary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: p.isLoading ? null : p.load,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-purchase',
        onPressed: () => _open(),
        backgroundColor: AppTheme.primary,
        icon: const Icon(Icons.add_rounded, color: Colors.white),
        label: const Text('New purchase', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          Container(
            color: AppTheme.surface,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _filters.entries
                    .map((f) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(f.value),
                            selected: p.status == f.key,
                            onSelected: (_) => p.setStatus(f.key),
                            selectedColor: AppTheme.primary.withValues(alpha: 0.15),
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
          if (p.status == 'Open' && p.items.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text('${p.items.length} open · money still out',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  Text(Fmt.money(p.openBalance),
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: p.load,
              child: _body(p),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(PurchaseProvider p) {
    if (p.isLoading && p.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (p.error != null && p.items.isEmpty) {
      return ListView(children: [
        const SizedBox(height: 80),
        const Icon(Icons.cloud_off_rounded, size: 48, color: AppTheme.textMuted),
        const SizedBox(height: 12),
        Text(p.error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
      ]);
    }
    if (p.items.isEmpty) {
      return ListView(children: const [
        SizedBox(height: 80),
        Icon(Icons.shopping_bag_outlined, size: 48, color: AppTheme.textMuted),
        SizedBox(height: 12),
        Text('No purchase entries here.\nTap "New purchase" to record money taken for buying stock.',
            textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
      ]);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      itemCount: p.items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _card(p.items[i]),
    );
  }

  Widget _card(PurchaseEntry e) {
    final Color statusColor = e.isSettled ? (e.isPosted ? AppTheme.success : AppTheme.info) : AppTheme.warning;
    final String statusText = e.isSettled ? (e.isPosted ? 'Posted' : 'Settled') : 'Open';
    return InkWell(
      onTap: () => _open(e),
      borderRadius: BorderRadius.circular(14),
      child: Container(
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
                    e.purpose.isNotEmpty ? e.purpose : (e.billSuppliers.isNotEmpty ? e.billSuppliers : 'Purchase #${e.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppTheme.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(statusText,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusColor)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [Fmt.day(e.date), e.shopName, if (e.person.isNotEmpty) e.person].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                _figure('Taken', Fmt.money(e.totalTaken, compact: true)),
                _figure('Bills (${e.billCount})', Fmt.money(e.billsAmount, compact: true)),
                _figure('Spent', Fmt.money(e.spent, compact: true)),
                if (!e.isSettled)
                  _figure('Balance', Fmt.money(e.balance, compact: true),
                      color: e.balance > 0 ? AppTheme.warning : AppTheme.textPrimary),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _figure(String label, String value, {Color color = AppTheme.textPrimary}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          ),
        ],
      );
}
