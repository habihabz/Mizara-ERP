import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/dashboard_provider.dart';
import '../../widgets/kpi.dart';

/// Online shop (shop.mizarafancy.com) orders: the md_* online figures of getMobileDashboard.
class OnlineOrdersScreen extends StatefulWidget {
  const OnlineOrdersScreen({super.key});

  @override
  State<OnlineOrdersScreen> createState() => _OnlineOrdersScreenState();
}

class _OnlineOrdersScreenState extends State<OnlineOrdersScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<DashboardProvider>().load());
  }

  @override
  Widget build(BuildContext context) {
    final dash = context.watch<DashboardProvider>();
    final d = dash.data;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Online Orders'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: dash.isLoading ? null : dash.load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: dash.load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: d == null
              ? [
                  Padding(
                    padding: const EdgeInsets.all(40),
                    child: Center(
                      child: dash.isLoading
                          ? const CircularProgressIndicator()
                          : Text(dash.error ?? 'No data yet. Pull down to refresh.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
                    ),
                  ),
                ]
              : _content(dash, d),
        ),
      ),
    );
  }

  List<Widget> _content(DashboardProvider dash, Map<String, dynamic> d) {
    final newOrders = Fmt.toInt(d['md_new_orders']);
    final toShip = Fmt.toInt(d['md_to_ship']);
    return [
      const KpiHeader('SALES'),
      KpiGrid([
        KpiCard('Sales today', Fmt.money(d['md_sales_today'], compact: true),
            '${Fmt.toInt(d['md_orders_today'])} orders', Icons.today_rounded, AppTheme.primary),
        KpiCard('This month', Fmt.money(d['md_sales_month'], compact: true),
            '${Fmt.toInt(d['md_orders_month'])} orders', Icons.calendar_month_rounded, AppTheme.info),
      ]),
      const SizedBox(height: 18),
      const KpiHeader('TO DO'),
      KpiGrid([
        KpiCard('New orders', '$newOrders', 'waiting to confirm', Icons.notifications_active_rounded,
            newOrders > 0 ? AppTheme.danger : AppTheme.textSecondary),
        KpiCard('To ship', '$toShip', 'confirmed / ready to ship', Icons.inventory_2_rounded,
            toShip > 0 ? AppTheme.warning : AppTheme.textSecondary),
        KpiCard('In transit', '${Fmt.toInt(d['md_in_transit'])}', 'with the courier', Icons.local_shipping_rounded,
            AppTheme.accent),
      ]),
      const SizedBox(height: 16),
      const Text(
        'Sales leave out cancelled orders and unpaid online payments. Confirm and ship orders in the web ERP.',
        style: TextStyle(fontSize: 11, color: AppTheme.textMuted, height: 1.4),
      ),
      if (dash.loadedAt != null) ...[
        const SizedBox(height: 6),
        Text('Updated ${DateFormat('hh:mm a').format(dash.loadedAt!)}',
            style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
      ],
    ];
  }
}
