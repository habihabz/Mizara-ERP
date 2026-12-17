import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/shop_provider.dart';
import '../widgets/common.dart';
import 'product_list_screen.dart';

/// Category tree (drill down) — same tree as the website's mega menu.
class CategoriesScreen extends StatelessWidget {
  final int parent;
  final String? title;
  const CategoriesScreen({super.key, this.parent = 0, this.title});

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopProvider>();
    final list = parent == 0
        ? shop.categories.where((c) => Fmt.i(c['cat_parent']) == 0).toList()
        : shop.childrenOf(parent);

    return Scaffold(
      appBar: AppBar(title: Text(title ?? 'Categories')),
      body: list.isEmpty
          ? (shop.loading
              ? const Center(child: CircularProgressIndicator(color: Brand.green))
              : const EmptyState(icon: Icons.category_outlined, title: 'No categories yet'))
          : RefreshIndicator(
              color: Brand.green,
              onRefresh: () => shop.load(force: true),
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: list.length + (parent == 0 ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  if (parent == 0 && i == 0) {
                    return _tile(context, null, 'All products', null, null);
                  }
                  final c = list[parent == 0 ? i - 1 : i];
                  return _tile(context, c, Fmt.s(c['cat_name']), Fmt.s(c['cat_image']),
                      '${Fmt.i(c['cat_product_count'])} products');
                },
              ),
            ),
    );
  }

  Widget _tile(BuildContext context, Json? c, String name, String? image, String? sub) {
    final shop = context.read<ShopProvider>();
    final hasChildren = c != null && shop.childrenOf(Fmt.i(c['cat_id'])).isNotEmpty;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: SizedBox(
          width: 48,
          height: 48,
          child: c == null
              ? const CircleAvatar(backgroundColor: Brand.greenLight, child: Icon(Icons.apps_rounded, color: Brand.green))
              : ClipOval(child: NetImage(image)),
        ),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: sub == null ? null : Text(sub, style: const TextStyle(fontSize: 12, color: Brand.muted)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () {
          if (hasChildren) {
            Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => _SubCategories(category: c)));
          } else {
            Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => ProductListScreen(title: name, category: c == null ? null : Fmt.s(c['cat_slug']))));
          }
        },
      ),
    );
  }
}

/// A category with children: an "All …" tile first, then the sub-categories.
class _SubCategories extends StatelessWidget {
  final Json category;
  const _SubCategories({required this.category});

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopProvider>();
    final name = Fmt.s(category['cat_name']);
    final kids = shop.childrenOf(Fmt.i(category['cat_id']));
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: kids.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          if (i == 0) {
            return Material(
              color: Brand.greenLight,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: const Icon(Icons.grid_view_rounded, color: Brand.green),
                title: Text('All $name', style: const TextStyle(fontWeight: FontWeight.w600, color: Brand.green)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Brand.green),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => ProductListScreen(title: name, category: Fmt.s(category['cat_slug'])))),
              ),
            );
          }
          final c = kids[i - 1];
          final hasKids = shop.childrenOf(Fmt.i(c['cat_id'])).isNotEmpty;
          return Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              leading: SizedBox(width: 48, height: 48, child: ClipOval(child: NetImage(Fmt.s(c['cat_image'])))),
              title: Text(Fmt.s(c['cat_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${Fmt.i(c['cat_product_count'])} products',
                  style: const TextStyle(fontSize: 12, color: Brand.muted)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => hasKids
                      ? _SubCategories(category: c)
                      : ProductListScreen(title: Fmt.s(c['cat_name']), category: Fmt.s(c['cat_slug'])),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
