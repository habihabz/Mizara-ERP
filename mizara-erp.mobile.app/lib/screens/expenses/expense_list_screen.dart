import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/expense_provider.dart';
import 'expense_form_screen.dart';

/// Shop expenses for a period with the total; tap one to edit, + to add.
class ExpenseListScreen extends StatefulWidget {
  const ExpenseListScreen({super.key});

  /// Opens the add form; true when an expense was saved.
  static Future<bool> add(BuildContext context) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
    );
    return saved == true;
  }

  @override
  State<ExpenseListScreen> createState() => _ExpenseListScreenState();
}

class _ExpenseListScreenState extends State<ExpenseListScreen> {
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ExpenseProvider>().load());
  }

  Future<void> _open({int id = 0}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ExpenseFormScreen(expenseId: id)),
    );
    if (saved == true && mounted) {
      _changed = true;
      context.read<ExpenseProvider>().load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<ExpenseProvider>();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Expenses')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _open(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Expense'),
        ),
        body: RefreshIndicator(
          onRefresh: prov.load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: ExpensePeriod.values
                    .map((p) => ChoiceChip(
                          label: Text(p.label),
                          selected: prov.period == p,
                          onSelected: prov.isLoading ? null : (_) => prov.setPeriod(p),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 12),
              _totalCard(prov),
              const SizedBox(height: 12),
              if (prov.isLoading && prov.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (prov.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text(prov.error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
                )
              else if (prov.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Text('No expenses in this period.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
                )
              else
                ...prov.items.map(_row),
            ],
          ),
        ),
      ),
    );
  }

  Widget _totalCard(ExpenseProvider prov) {
    final cash = prov.items.where((e) => e.mode == 'Cash').fold(0.0, (s, e) => s + e.amount);
    final bank = prov.items.where((e) => e.mode == 'Bank').fold(0.0, (s, e) => s + e.amount);
    final purchase = prov.total - cash - bank;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppTheme.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${prov.period.label} · ${prov.items.length} expenses',
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Fmt.money(prov.total),
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.danger)),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _split('Cash', cash),
              _split('Bank', bank),
              if (purchase > 0) _split('Purchase', purchase),
            ],
          ),
        ],
      ),
    );
  }

  Widget _split(String label, double v) =>
      Text('$label ${Fmt.money(v)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600));

  Widget _row(ExpenseEntry e) {
    final sub = [
      Fmt.day(e.date),
      if (e.categoryName.isNotEmpty) e.categoryName,
      if (e.paidTo.isNotEmpty) e.paidTo,
    ].join(' · ');
    final mode = e.isPurchase ? 'Purchase' : (e.mode == 'Bank' && e.accountName.isNotEmpty ? e.accountName : e.mode);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _open(id: e.id),
        title: Text(e.description, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(Fmt.money(e.amount), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              Text(mode,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: e.isPurchase ? AppTheme.warning : AppTheme.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
