import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/api_service.dart';
import '../../core/services/session_service.dart';
import '../../core/utils/format.dart';
import '../../core/utils/full_site.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/sales_provider.dart';
import '../sales/sales_screen.dart';
import '../items/items_screen.dart';
import '../../providers/items_provider.dart';
import '../online/online_orders_screen.dart';
import '../../widgets/kpi.dart';
import '../purchase/purchase_form_screen.dart';
import '../purchase/purchase_list_screen.dart';
import '../expenses/expense_list_screen.dart';
import '../money/cash_bank_screen.dart';
import '../reorder/supplier_reorder_screen.dart';
import '../staff/attendance_screen.dart';
import '../staff/salary_screen.dart';
import '../../providers/staff_provider.dart';
import '../../providers/expense_provider.dart';
import '../chat/chat_screen.dart';
import '../menu/menu_screen.dart';
import '../settings/settings_screen.dart';
import '../auth/login_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkSessionValidity();
      // a fresh sign-in: never show the previous user's figures
      context.read<SalesProvider>().clear();
      context.read<ItemsProvider>().clear();
      context.read<ExpenseProvider>().clear();
      context.read<StaffProvider>().clear();
      context.read<DashboardProvider>()
        ..clear()
        ..load();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkSessionValidity();
    }
  }

  /// On open / resume: renew a remembered session if its token is about to run out.
  Future<void> _checkSessionValidity() async {
    try {
      final token = await SessionService.validToken();
      if (token == null) {
        ApiService.notifySessionExpired('Your session has timed out. Please sign in again.');
      }
    } on SessionOfflineException {
      // offline: stay signed in; the next request renews once the server is reachable
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages = [
      _buildDashboardHome(),
      const SalesScreen(),
      const ItemsScreen(),
      const PurchaseListScreen(),
      const MenuScreen(),
    ];

    return Scaffold(
      backgroundColor: AppTheme.background,
      drawer: _buildDrawer(),
      floatingActionButton: _currentIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ChatScreen()),
                );
              },
              backgroundColor: AppTheme.primary,
              elevation: 4,
              icon: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
              label: const Text(
                'AI Assistant',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  letterSpacing: 0.3,
                ),
              ),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            )
          : null,
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: AppTheme.border, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
          backgroundColor: AppTheme.surface,
          indicatorColor: AppTheme.primary.withValues(alpha: 0.12),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard, color: AppTheme.primary),
              label: 'Dashboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.point_of_sale_outlined),
              selectedIcon: Icon(Icons.point_of_sale_rounded, color: AppTheme.primary),
              label: 'Sales',
            ),
            NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded, color: AppTheme.primary),
              label: 'Items',
            ),
            NavigationDestination(
              icon: Icon(Icons.shopping_bag_outlined),
              selectedIcon: Icon(Icons.shopping_bag_rounded, color: AppTheme.primary),
              label: 'Purchase',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded, color: AppTheme.primary),
              label: 'Menus',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDashboardHome() {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    final todayFormatted = DateFormat('EEEE, dd MMMM yyyy').format(DateTime.now());

    return RefreshIndicator(
      onRefresh: () => context.read<DashboardProvider>().load(),
      child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        // App Bar
        SliverAppBar(
          floating: true,
          pinned: true,
          elevation: 0,
          toolbarHeight: 64,
          backgroundColor: AppTheme.surface,
          leading: Builder(
            builder: (ctx) => IconButton(
              icon: const Icon(Icons.menu_rounded, color: AppTheme.textPrimary),
              tooltip: 'Navigation Menu',
              onPressed: () => Scaffold.of(ctx).openDrawer(),
            ),
          ),
          titleSpacing: 4,
          title: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Hello, ${user?.name.isNotEmpty ?? false ? user!.name : (user?.username ?? 'Executive')}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${user?.roleName ?? "Administrator"} • Mizara ERP',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/images/mizara-logo.png',
                  height: 24,
                  errorBuilder: (_, _, _) => const SizedBox(),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.settings_outlined, color: AppTheme.textPrimary, size: 22),
              tooltip: 'Settings',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                );
              },
            ),
            const SizedBox(width: 4),
          ],
        ),

        // Main Body List
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // Date Banner
              Text(
                todayFormatted,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),

              const SizedBox(height: 16),

              // Shop (till) sales from Qbizo: the main figures
              _buildTillSales(),

              // Everything else is one tap away
              _buildQuickShortcuts(),

              if (context.watch<DashboardProvider>().loadedAt != null) ...[
                const SizedBox(height: 14),
                Text(
                    'Updated ${DateFormat('hh:mm a').format(context.watch<DashboardProvider>().loadedAt!)} · pull down to refresh',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ],

              const SizedBox(height: 80),
            ]),
          ),
        ),
      ],
      ),
    );
  }

  // ─── Shop (till) sales, Qbizo ───
  Widget _buildTillSales() {
    final dash = context.watch<DashboardProvider>();
    if (dash.tillNoAccess) return const SizedBox(); // role without Qbizo Reports: section hidden
    final t = dash.tillToday;
    final m = dash.tillMonth;
    void openSales() => setState(() => _currentIndex = 1);

    if (t == null || m == null) {
      if (dash.tillError == null) return const SizedBox(); // first load still running
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _kpiHeader('SHOP SALES'),
          Text(dash.tillError!, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ]),
      );
    }

    double net(Map<String, dynamic> x) => Fmt.toDouble(x['sales']) - Fmt.toDouble(x['returns']);
    final today = net(t);
    final bills = Fmt.toInt(t['bills']);
    final y = dash.tillYesterday;
    final yNet = y == null ? null : net(y);
    final change = (yNet != null && yNet > 0) ? (today - yNet) * 100 / yNet : null;
    final lastBill = Fmt.date(t['last_bill']);

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kpiHeader('SHOP SALES'),
          // today, large
          InkWell(
            onTap: openSales,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F766E), Color(0xFF115E59)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Expanded(
                      child: Text('Sales today',
                          style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                    const Text('Details', style: TextStyle(color: Colors.white70, fontSize: 11)),
                    const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 18),
                  ]),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(Fmt.money(today, compact: true),
                        style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (change != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                          child: Text(
                            '${change >= 0 ? '▲' : '▼'} ${change.abs().toStringAsFixed(change.abs() < 10 ? 1 : 0)}%',
                            style: TextStyle(
                                color: change >= 0 ? const Color(0xFF34D399) : const Color(0xFFFCA5A5),
                                fontSize: 12,
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                      Text(
                        [
                          '$bills bills',
                          if (bills > 0) 'avg ${Fmt.money(today / bills, compact: true)}',
                          if (yNet != null) 'yesterday ${Fmt.money(yNet, compact: true)}',
                        ].join(' · '),
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [
                      'Cash ${Fmt.money(t['cash'], compact: true)}',
                      'UPI / card ${Fmt.money(t['bank'], compact: true)}',
                      if (lastBill != null) 'last bill ${DateFormat('hh:mm a').format(lastBill)}',
                    ].join(' · '),
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openOnlineOrders() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const OnlineOrdersScreen()),
      );

  Widget _kpiHeader(String text) => KpiHeader(text);

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  /// Home quick-access grid: 3 tiles a row on phones, 4 on wider screens.
  Widget _buildQuickShortcuts() {
    final tiles = <Widget>[
      _buildShortcutButton(
          title: 'Cash & Bank', subtitle: 'Cash box, bank', icon: Icons.account_balance_wallet_rounded,
          color: const Color(0xFF07533D), onTap: () => _push(const CashBankScreen())),
      _buildShortcutButton(
          title: 'Reorder', subtitle: 'By supplier', icon: Icons.local_shipping_rounded,
          color: AppTheme.warning, onTap: () => _push(const SupplierReorderScreen())),
      _buildShortcutButton(
          title: 'Attendance', subtitle: 'Staff in / out', icon: Icons.how_to_reg_rounded,
          color: const Color(0xFF0E7490), onTap: () => _push(const AttendanceScreen())),
      _buildShortcutButton(
          title: 'Staff Salary', subtitle: 'Advance, purchases', icon: Icons.calculate_rounded,
          color: const Color(0xFF9333EA), onTap: () => _push(const SalaryScreen())),
      _buildShortcutButton(
          title: 'Shop Sales', subtitle: 'Reports', icon: Icons.point_of_sale_rounded,
          color: AppTheme.info, onTap: () => setState(() => _currentIndex = 1)),
      _buildShortcutButton(
          title: 'Items & Stock', subtitle: 'Search, scan', icon: Icons.inventory_2_rounded,
          color: AppTheme.primary, onTap: () => setState(() => _currentIndex = 2)),
      _buildShortcutButton(
          title: 'New Purchase', subtitle: 'Money, bills', icon: Icons.add_shopping_cart_rounded,
          color: AppTheme.accent,
          onTap: () async {
            final saved = await Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => const PurchaseFormScreen()),
            );
            if (saved == true && mounted) context.read<DashboardProvider>().load();
          }),
      _buildShortcutButton(
          title: 'Purchases', subtitle: 'Money out', icon: Icons.shopping_bag_rounded,
          color: AppTheme.accent, onTap: () => setState(() => _currentIndex = 3)),
      _buildShortcutButton(
          title: 'Add Expense', subtitle: 'Cash or bank', icon: Icons.payments_rounded,
          color: AppTheme.danger, onTap: _addExpense),
      _buildShortcutButton(
          title: 'Expenses', subtitle: 'List', icon: Icons.receipt_long_rounded,
          color: AppTheme.danger, onTap: _openExpenses),
      _buildShortcutButton(
          title: 'Online Orders', subtitle: _onlineSubtitle(), icon: Icons.language_rounded,
          color: AppTheme.info, onTap: _openOnlineOrders),
      _buildShortcutButton(
          title: 'AI Assistant', subtitle: 'Ask', icon: Icons.auto_awesome_rounded,
          color: const Color(0xFF7C3AED), onTap: () => _push(const ChatScreen())),
      _buildShortcutButton(
          title: 'All Menus', subtitle: 'ERP modules', icon: Icons.grid_view_rounded,
          color: AppTheme.textSecondary, onTap: () => setState(() => _currentIndex = 4)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const KpiHeader('QUICK ACCESS'),
        LayoutBuilder(builder: (ctx, c) {
          final cols = c.maxWidth >= 520 ? 4 : 3;
          const gap = 10.0;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final t in tiles) SizedBox(width: w, child: t)],
          );
        }),
      ],
    );
  }

  Future<void> _addExpense() async {
    final saved = await ExpenseListScreen.add(context);
    if (saved && mounted) context.read<DashboardProvider>().load();
  }

  Future<void> _openExpenses() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ExpenseListScreen()),
    );
    if (changed == true && mounted) context.read<DashboardProvider>().load();
  }

  /// "3 new" when online orders wait to be confirmed.
  String _onlineSubtitle() {
    final d = context.watch<DashboardProvider>().data;
    final n = d == null ? 0 : Fmt.toInt(d['md_new_orders']);
    return n > 0 ? '$n new to confirm' : 'Website orders';
  }

  Widget _buildShortcutButton({
    required String title,
    String? subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDrawer() {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    return Drawer(
      backgroundColor: AppTheme.surface,
      child: Column(
        children: [
          // Drawer Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 50, 20, 24),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0D9488), Color(0xFF0F766E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: Colors.white,
                  child: Text(
                    (user?.name.isNotEmpty ?? false)
                        ? user!.name.substring(0, 1).toUpperCase()
                        : 'M',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name.isNotEmpty ?? false
                            ? user!.name
                            : (user?.username ?? 'Executive'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.roleName ?? 'Administrator',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Drawer Links
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10),
              children: [
                ListTile(
                  leading: const Icon(Icons.dashboard_rounded, color: AppTheme.primary),
                  title: const Text('Dashboard'),
                  selected: _currentIndex == 0,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _currentIndex = 0);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF07533D)),
                  title: const Text('Cash & Bank'),
                  onTap: () {
                    Navigator.pop(context);
                    _push(const CashBankScreen());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.local_shipping_rounded, color: AppTheme.warning),
                  title: const Text('Reorder by Supplier'),
                  onTap: () {
                    Navigator.pop(context);
                    _push(const SupplierReorderScreen());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.how_to_reg_rounded, color: Color(0xFF0E7490)),
                  title: const Text('Staff Attendance'),
                  onTap: () {
                    Navigator.pop(context);
                    _push(const AttendanceScreen());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.calculate_rounded, color: Color(0xFF9333EA)),
                  title: const Text('Staff Salary'),
                  onTap: () {
                    Navigator.pop(context);
                    _push(const SalaryScreen());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.point_of_sale_rounded, color: AppTheme.info),
                  title: const Text('Shop Sales'),
                  selected: _currentIndex == 1,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _currentIndex = 1);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.inventory_2_rounded, color: AppTheme.warning),
                  title: const Text('Items & Stock'),
                  selected: _currentIndex == 2,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _currentIndex = 2);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.language_rounded, color: AppTheme.info),
                  title: const Text('Online Orders'),
                  onTap: () {
                    Navigator.pop(context);
                    _openOnlineOrders();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.shopping_bag_rounded, color: AppTheme.accent),
                  title: const Text('Purchase Entry'),
                  selected: _currentIndex == 3,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _currentIndex = 3);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.payments_rounded, color: AppTheme.danger),
                  title: const Text('Expenses'),
                  onTap: () {
                    Navigator.pop(context);
                    _openExpenses();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF7C3AED)),
                  title: const Text('AI Assistant'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ChatScreen()),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.grid_view_rounded, color: AppTheme.primary),
                  title: const Text('All ERP Modules & Menus'),
                  selected: _currentIndex == 4,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _currentIndex = 4);
                  },
                ),
                if (kIsWeb)
                  ListTile(
                    leading: const Icon(Icons.desktop_windows_outlined, color: AppTheme.textSecondary),
                    title: const Text('Full ERP (desktop view)'),
                    onTap: () {
                      Navigator.pop(context);
                      FullSite.open();
                    },
                  ),
                const Divider(color: AppTheme.border),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('Settings & Server Config'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    );
                  },
                ),
              ],
            ),
          ),

          // Footer Logout
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: ListTile(
              leading: const Icon(Icons.logout_rounded, color: AppTheme.danger),
              title: const Text(
                'Log Out',
                style: TextStyle(
                  color: AppTheme.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () async {
                Navigator.pop(context);
                await auth.logout();
                if (mounted) {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                    (route) => false,
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
