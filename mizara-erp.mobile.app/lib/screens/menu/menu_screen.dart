import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../chat/chat_screen.dart';
import '../settings/settings_screen.dart';
import '../auth/login_screen.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  String _search = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onMenuItemTapped(_MenuActionItem item) {
    if (item.route.contains('chat')) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const ChatScreen(),
        ),
      );
    } else if (item.route.contains('server') || item.route.contains('settings')) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const SettingsScreen(),
        ),
      );
    } else if (item.route.contains('profile') || item.route.contains('account')) {
      _showAccountDialog();
    }
  }

  void _showAccountDialog() {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.account_circle, color: AppTheme.primary, size: 24),
            ),
            const SizedBox(width: 12),
            const Text(
              'User Profile',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildProfileInfoRow('Name', user?.name.isNotEmpty ?? false ? user!.name : 'Administrator'),
            _buildProfileInfoRow('Username', user?.username ?? 'admin'),
            _buildProfileInfoRow('Role', user?.roleName ?? 'Super Administrator'),
            _buildProfileInfoRow('Role ID', user?.roleId.toString() ?? '1'),
            _buildProfileInfoRow('Server', auth.serverUrl),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.danger,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            icon: const Icon(Icons.logout_rounded, size: 16),
            label: const Text('Log Out'),
            onPressed: () async {
              Navigator.pop(ctx);
              await auth.logout();
              if (mounted) {
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                  (route) => false,
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildProfileInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<_MenuCategory> _getActiveMobileCategories() {
    return [
      _MenuCategory(
        title: 'AI & Intelligence',
        icon: Icons.auto_awesome_rounded,
        items: [
          _MenuActionItem(
            title: 'AI Assistant',
            subtitle: 'Ask questions, query live ERP database, render tables & charts',
            route: '/chat',
            icon: Icons.smart_toy_rounded,
            badge: 'AI LIVE',
          ),
        ],
      ),
      _MenuCategory(
        title: 'Settings & System',
        icon: Icons.settings_rounded,
        items: [
          _MenuActionItem(
            title: 'Server & Connection Settings',
            subtitle: 'Configure API endpoint URL, timeout & security overrides',
            route: '/settings/server',
            icon: Icons.dns_rounded,
            badge: 'CONFIG',
          ),
          _MenuActionItem(
            title: 'User Profile & Security',
            subtitle: 'View active session details, user role & authentication',
            route: '/settings/profile',
            icon: Icons.person_outline_rounded,
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final allCategories = _getActiveMobileCategories();

    // Filter by search
    final filteredCategories = allCategories
        .map((cat) {
          if (_search.isEmpty) return cat;
          final q = _search.toLowerCase();
          final matchingItems = cat.items.where((item) {
            return item.title.toLowerCase().contains(q) ||
                item.subtitle.toLowerCase().contains(q);
          }).toList();
          if (matchingItems.isNotEmpty || cat.title.toLowerCase().contains(q)) {
            return _MenuCategory(
              title: cat.title,
              icon: cat.icon,
              items: matchingItems.isNotEmpty ? matchingItems : cat.items,
            );
          }
          return null;
        })
        .whereType<_MenuCategory>()
        .toList();

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text(
          'ERP Navigation Menus',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
      ),
      body: Column(
        children: [
          // User Info Summary Card
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.account_circle_outlined,
                    color: AppTheme.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name.isNotEmpty ?? false ? user!.name : (user?.username ?? 'Administrator'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${user?.roleName ?? "Administrator"} • ${auth.serverUrl}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.settings_outlined, size: 20),
                  color: AppTheme.textSecondary,
                  tooltip: 'Server Settings',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    );
                  },
                ),
              ],
            ),
          ),

          // Search Box
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search active mobile modules...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _search.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          setState(() {
                            _searchController.clear();
                            _search = '';
                          });
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppTheme.surface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppTheme.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppTheme.border),
                ),
              ),
              onChanged: (val) {
                setState(() {
                  _search = val.trim();
                });
              },
            ),
          ),

          // Menu Categories List
          Expanded(
            child: filteredCategories.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.search_off_rounded, size: 48, color: AppTheme.textSecondary.withValues(alpha: 0.5)),
                        const SizedBox(height: 12),
                        const Text(
                          'No matching modules found',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: filteredCategories.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 14),
                    itemBuilder: (context, index) {
                      final cat = filteredCategories[index];
                      return Container(
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Category Header
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(7),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(cat.icon, color: AppTheme.primary, size: 18),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    cat.title,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${cat.items.length} ${cat.items.length == 1 ? "Item" : "Items"}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 1, color: AppTheme.border),

                            // Items List
                            ...cat.items.map((item) {
                              final isConsolidated = item.route.contains('consolidated');
                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: (isConsolidated ? AppTheme.accent : AppTheme.primary).withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    item.icon,
                                    size: 20,
                                    color: isConsolidated ? AppTheme.accent : AppTheme.primary,
                                  ),
                                ),
                                title: Text(
                                  item.title,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  item.subtitle,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                                trailing: item.badge != null
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: (item.badge == 'ACTIVE' ? AppTheme.accent : AppTheme.primary).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          item.badge!,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: item.badge == 'ACTIVE' ? AppTheme.accent : AppTheme.primary,
                                          ),
                                        ),
                                      )
                                    : const Icon(Icons.arrow_forward_ios, size: 12, color: AppTheme.textSecondary),
                                onTap: () => _onMenuItemTapped(item),
                              );
                            }),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _MenuCategory {
  final String title;
  final IconData icon;
  final List<_MenuActionItem> items;

  _MenuCategory({
    required this.title,
    required this.icon,
    required this.items,
  });
}

class _MenuActionItem {
  final String title;
  final String subtitle;
  final String route;
  final IconData icon;
  final String? badge;

  _MenuActionItem({
    required this.title,
    required this.subtitle,
    required this.route,
    required this.icon,
    this.badge,
  });
}
