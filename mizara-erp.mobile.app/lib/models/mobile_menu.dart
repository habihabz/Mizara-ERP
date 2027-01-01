/// A staff-app screen the signed-in user may open (Masters > Mobile Menu Allocation in the ERP).
class MobileScreen {
  final String key;
  final String name;
  final int sort;
  final bool home; // tile on the home page (else drawer only)
  const MobileScreen(this.key, this.name, {this.sort = 0, this.home = true});

  factory MobileScreen.fromJson(Map<String, dynamic> j) => MobileScreen(
    j['mm_key']?.toString() ?? '',
    j['mm_name']?.toString() ?? '',
    sort: int.tryParse(j['sort']?.toString() ?? '') ?? 0,
    home: j['home_yn']?.toString() != 'N',
  );

  Map<String, dynamic> toJson() => {'mm_key': key, 'mm_name': name, 'sort': sort, 'home_yn': home ? 'Y' : 'N'};

  /// Screen keys known to this app version, in default order (used until the server answers, or when it is an older
  /// server without allocation).
  /// Screens that work on every staff member's data: shown only to admins / the StaffSupervisor option.
  static const List<String> supervisorKeys = ['attendance', 'staff_salary'];

  static const List<String> allKeys = [
    'my_attendance',
    'cash_bank',
    'daily_cash',
    'money_book',
    'reorder',
    'purchase_dash',
    'stock_ageing',
    'weekly_offers',
    'attendance',
    'staff_salary',
    'shop_sales',
    'items',
    'item_photos',
    'new_purchase',
    'purchases',
    'add_expense',
    'expenses',
    'online_orders',
    'qbizo_customers',
    'shop_documents',
    'ai_assistant',
    'all_menus',
  ];
}
