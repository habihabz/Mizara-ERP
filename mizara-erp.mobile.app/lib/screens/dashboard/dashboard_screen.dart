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
import '../money/money_book_screen.dart';
import '../money/daily_cash_screen.dart';
import '../customers/qbizo_customers_screen.dart';
import '../../core/services/update_service.dart';
import '../reorder/supplier_reorder_screen.dart';
import '../purchase/purchase_dashboard_screen.dart';
import '../stock/stock_ageing_screen.dart';
import '../stock/weekly_offers_screen.dart';
import '../items/item_photos_screen.dart';
import '../staff/attendance_screen.dart';
import '../staff/my_attendance_screen.dart';
import '../shops/shop_documents_screen.dart';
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

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  String _tab = 'home'; // bottom tab: home, sales, items, purchase, menus

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkSessionValidity();
      UpdateService.check(context); // Android: newer APK on the server -> ask to update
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

  /// Bottom tabs after Dashboard and the app screens that unlock each (Mobile Menu Allocation).
  static const Map<String, List<String>> _tabScreens = {
    'sales': ['shop_sales'],
    'items': ['items'],
    'purchase': ['purchases', 'new_purchase'],
    'menus': ['all_menus'],
  };

  static const Map<String, NavigationDestination> _tabNav = {
    'home': NavigationDestination(
      icon: Icon(Icons.dashboard_outlined),
      selectedIcon: Icon(Icons.dashboard, color: AppTheme.primary),
      label: 'Dashboard',
    ),
    'sales': NavigationDestination(
      icon: Icon(Icons.point_of_sale_outlined),
      selectedIcon: Icon(Icons.point_of_sale_rounded, color: AppTheme.primary),
      label: 'Sales',
    ),
    'items': NavigationDestination(
      icon: Icon(Icons.inventory_2_outlined),
      selectedIcon: Icon(Icons.inventory_2_rounded, color: AppTheme.primary),
      label: 'Items',
    ),
    'purchase': NavigationDestination(
      icon: Icon(Icons.shopping_bag_outlined),
      selectedIcon: Icon(Icons.shopping_bag_rounded, color: AppTheme.primary),
      label: 'Purchase',
    ),
    'menus': NavigationDestination(
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view_rounded, color: AppTheme.primary),
      label: 'Menus',
    ),
  };

  List<String> _tabs(AuthProvider auth) => [
    'home',
    ..._tabScreens.entries.where((e) => auth.canAny(e.value)).map((e) => e.key),
  ];

  void _openTab(String tab) {
    if (!_tabs(context.read<AuthProvider>()).contains(tab)) return;
    setState(() => _tab = tab);
  }

  Widget _tabPage(String tab) => switch (tab) {
    'sales' => const SalesScreen(),
    'items' => const ItemsScreen(),
    'purchase' => const PurchaseListScreen(),
    'menus' => const MenuScreen(),
    _ => _buildDashboardHome(),
  };

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final tabs = _tabs(auth);
    final index = tabs.contains(_tab) ? tabs.indexOf(_tab) : 0;

    return Scaffold(
      backgroundColor: AppTheme.background,
      drawer: _buildDrawer(),
      floatingActionButton: index == 0 && auth.can('ai_assistant')
          ? FloatingActionButton.extended(
              onPressed: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatScreen()));
              },
              backgroundColor: AppTheme.primary,
              elevation: 4,
              icon: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
              label: const Text(
                'AI Assistant',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 0.3),
              ),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            )
          : null,
      body: IndexedStack(index: index, children: [for (final t in tabs) _tabPage(t)]),
      bottomNavigationBar: tabs.length < 2
          ? null
          : Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppTheme.border, width: 1)),
              ),
              child: NavigationBar(
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => _tab = tabs[i]),
                backgroundColor: AppTheme.surface,
                indicatorColor: AppTheme.primary.withValues(alpha: 0.12),
                destinations: [for (final t in tabs) _tabNav[t]!],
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
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${user?.roleName ?? "Administrator"} • Mizara ERP',
                        style: const TextStyle(fontSize: 11, color: AppTheme.primary, fontWeight: FontWeight.w600),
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
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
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
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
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
                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                  ),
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
    void openSales() => _openTab('sales');

    if (t == null || m == null) {
      if (dash.tillError == null) return const SizedBox(); // first load still running
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kpiHeader('SHOP SALES'),
            Text(dash.tillError!, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          ],
        ),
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
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Sales today',
                          style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const Text('Details', style: TextStyle(color: Colors.white70, fontSize: 11)),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 18),
                    ],
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      Fmt.money(today, compact: true),
                      style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900),
                    ),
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
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${change >= 0 ? '▲' : '▼'} ${change.abs().toStringAsFixed(change.abs() < 10 ? 1 : 0)}%',
                            style: TextStyle(
                              color: change >= 0 ? const Color(0xFF34D399) : const Color(0xFFFCA5A5),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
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

  void _openOnlineOrders() => Navigator.push(context, MaterialPageRoute(builder: (_) => const OnlineOrdersScreen()));

  Widget _kpiHeader(String text) => KpiHeader(text);

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  /// Every app screen with its home tile and drawer entry. Shown only when the role has it (Masters > Mobile Menu
  /// Allocation in the ERP), in the allocated order; keys = MobileMenus.mm_key.
  Map<String, _AppScreen> _screenDefs() => {
    'my_attendance': _AppScreen(
      'My Attendance',
      'Start day, my pay',
      Icons.badge_rounded,
      const Color(0xFF0369A1),
      () => _push(const MyAttendanceScreen()),
      drawer: 'My Attendance & Pay',
    ),
    'cash_bank': _AppScreen(
      'Cash & Bank',
      'Cash box, bank',
      Icons.account_balance_wallet_rounded,
      const Color(0xFF07533D),
      () => _push(const CashBankScreen()),
    ),
    'daily_cash': _AppScreen(
      'Daily Cash',
      'Open & close day',
      Icons.point_of_sale_rounded,
      const Color(0xFFB45309),
      () => _push(const DailyCashScreen()),
    ),
    'money_book': _AppScreen(
      'Money Book',
      'Pots, owner, journal',
      Icons.savings_rounded,
      const Color(0xFF7C3AED),
      () => _push(const MoneyBookScreen()),
    ),
    'reorder': _AppScreen(
      'Reorder',
      'By supplier',
      Icons.local_shipping_rounded,
      AppTheme.warning,
      () => _push(const SupplierReorderScreen()),
      drawer: 'Reorder by Supplier',
    ),
    'purchase_dash': _AppScreen(
      'Purchases',
      'Dashboard',
      Icons.shopping_bag_rounded,
      const Color(0xFF0F766E),
      () => _push(const PurchaseDashboardScreen()),
      drawer: 'Purchase Dashboard',
    ),
    'stock_ageing': _AppScreen(
      'Stock Ageing',
      'Old stock, days',
      Icons.hourglass_bottom_rounded,
      const Color(0xFFB45309),
      () => _push(const StockAgeingScreen()),
    ),
    'item_photos': _AppScreen(
      'Product Photos',
      'Scan, take photos',
      Icons.photo_camera_rounded,
      const Color(0xFF0E7490),
      () => _push(const ItemPhotosScreen()),
    ),
    'weekly_offers': _AppScreen(
      'Weekly Offers',
      'Pick offer items',
      Icons.local_offer_rounded,
      const Color(0xFFBE185D),
      () => _push(const WeeklyOffersScreen()),
      drawer: 'Weekly Offer Picker',
    ),
    'attendance': _AppScreen(
      'Attendance',
      'Staff in / out',
      Icons.how_to_reg_rounded,
      const Color(0xFF0E7490),
      () => _push(const AttendanceScreen()),
      drawer: 'Staff Attendance',
    ),
    'staff_salary': _AppScreen(
      'Staff Salary',
      'Advance, purchases',
      Icons.calculate_rounded,
      const Color(0xFF9333EA),
      () => _push(const SalaryScreen()),
    ),
    'shop_sales': _AppScreen(
      'Shop Sales',
      'Reports',
      Icons.point_of_sale_rounded,
      AppTheme.info,
      () => _openTab('sales'),
      tab: 'sales',
    ),
    'items': _AppScreen(
      'Items & Stock',
      'Search, scan',
      Icons.inventory_2_rounded,
      AppTheme.primary,
      () => _openTab('items'),
      tab: 'items',
    ),
    'new_purchase': _AppScreen(
      'New Purchase',
      'Money, bills',
      Icons.add_shopping_cart_rounded,
      AppTheme.accent,
      _newPurchase,
    ),
    'purchases': _AppScreen(
      'Purchases',
      'Money out',
      Icons.shopping_bag_rounded,
      AppTheme.accent,
      () => _openTab('purchase'),
      tab: 'purchase',
      drawer: 'Purchase Entry',
    ),
    'add_expense': _AppScreen('Add Expense', 'Cash or bank', Icons.payments_rounded, AppTheme.danger, _addExpense),
    'expenses': _AppScreen('Expenses', 'List', Icons.receipt_long_rounded, AppTheme.danger, _openExpenses),
    'online_orders': _AppScreen(
      'Online Orders',
      _onlineSubtitle(),
      Icons.language_rounded,
      AppTheme.info,
      _openOnlineOrders,
    ),
    'qbizo_customers': _AppScreen(
      'Customers',
      'WhatsApp invites',
      Icons.groups_rounded,
      const Color(0xFF128C7E),
      () => _push(const QbizoCustomersScreen()),
      drawer: 'Customers & WhatsApp Community',
    ),
    'shop_documents': _AppScreen(
      'Shop Documents',
      'GST, licences',
      Icons.folder_shared_rounded,
      const Color(0xFF475569),
      () => _push(const ShopDocumentsScreen()),
      drawer: 'Shop Details & Documents',
    ),
    'ai_assistant': _AppScreen(
      'AI Assistant',
      'Ask',
      Icons.auto_awesome_rounded,
      const Color(0xFF7C3AED),
      () => _push(const ChatScreen()),
    ),
    'all_menus': _AppScreen(
      'All Menus',
      'ERP modules',
      Icons.grid_view_rounded,
      AppTheme.textSecondary,
      () => _openTab('menus'),
      tab: 'menus',
      drawer: 'All ERP Modules & Menus',
    ),
  };

  Future<void> _newPurchase() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const PurchaseFormScreen()));
    if (saved == true && mounted) context.read<DashboardProvider>().load();
  }

  /// Home quick-access grid: 3 tiles a row on phones, 4 on wider screens.
  Widget _buildQuickShortcuts() {
    final auth = context.watch<AuthProvider>();
    final defs = _screenDefs();
    final tiles = <Widget>[
      for (final s in auth.screens)
        if (s.home && defs[s.key] != null)
          _buildShortcutButton(
            title: defs[s.key]!.title,
            subtitle: defs[s.key]!.subtitle,
            icon: defs[s.key]!.icon,
            color: defs[s.key]!.color,
            onTap: defs[s.key]!.onTap,
          ),
    ];
    if (!auth.screensKnown) {
      // the role's screens are not known yet: never show every screen meanwhile
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: auth.screensLoading
              ? const [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 10),
                  Text('Loading your screens…', style: TextStyle(color: AppTheme.textSecondary)),
                ]
              : [
                  const Flexible(
                    child: Text('Could not load your screens.', style: TextStyle(color: AppTheme.textSecondary)),
                  ),
                  TextButton(onPressed: auth.loadMobileMenus, child: const Text('Retry')),
                ],
        ),
      );
    }
    if (tiles.isEmpty) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const KpiHeader('QUICK ACCESS'),
        LayoutBuilder(
          builder: (ctx, c) {
            final cols = c.maxWidth >= 520 ? 4 : 3;
            const gap = 10.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final t in tiles) SizedBox(width: w, child: t)],
            );
          },
        ),
      ],
    );
  }

  Future<void> _addExpense() async {
    final saved = await ExpenseListScreen.add(context);
    if (saved && mounted) context.read<DashboardProvider>().load();
  }

  Future<void> _openExpenses() async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const ExpenseListScreen()));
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
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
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
                    (user?.name.isNotEmpty ?? false) ? user!.name.substring(0, 1).toUpperCase() : 'M',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.primary),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name.isNotEmpty ?? false ? user!.name : (user?.username ?? 'Executive'),
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.roleName ?? 'Administrator',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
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
                  selected: _tab == 'home',
                  onTap: () {
                    Navigator.pop(context);
                    _openTab('home');
                  },
                ),
                for (final s in auth.screens)
                  if (_screenDefs()[s.key] case final d?)
                    ListTile(
                      leading: Icon(d.icon, color: d.color),
                      title: Text(d.drawer ?? d.title),
                      selected: d.tab != null && _tab == d.tab,
                      onTap: () {
                        Navigator.pop(context);
                        d.onTap();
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
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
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
                style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w700),
              ),
              onTap: () async {
                Navigator.pop(context);
                await auth.logout();
                if (mounted) {
                  Navigator.of(
                    context,
                  ).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (route) => false);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Home tile + drawer entry of one app screen.
class _AppScreen {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final String? tab; // bottom tab it opens
  final String? drawer; // drawer label when different from the title
  const _AppScreen(this.title, this.subtitle, this.icon, this.color, this.onTap, {this.tab, this.drawer});
}
