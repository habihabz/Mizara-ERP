import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/config.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/shop_provider.dart';
import '../widgets/common.dart';
import 'product_list_screen.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ShopProvider>().load());
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopProvider>();
    final name = Fmt.s(shop.settings['shop_name']).isNotEmpty
        ? Fmt.s(shop.settings['shop_name'])
        : AppConfig.shopName;

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          const Icon(Icons.diamond_rounded, color: Brand.gold),
          const SizedBox(width: 8),
          Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: Brand.green,
        onRefresh: () => shop.load(force: true),
        child: shop.categories.isEmpty && shop.loading
            ? const Center(child: CircularProgressIndicator(color: Brand.green))
            : shop.categories.isEmpty && shop.error != null
                ? ListView(children: [
                    const SizedBox(height: 120),
                    EmptyState(
                      icon: Icons.wifi_off_rounded,
                      title: 'Could not load the shop',
                      text: shop.error,
                      action: FilledButton(onPressed: () => shop.load(force: true), child: const Text('Try again')),
                    ),
                  ])
                : ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      _SearchBox(),
                      _Hero(slides: shop.slides, shopName: name, tagline: Fmt.s(shop.settings['tagline'])),
                      if (shop.topCategories.isNotEmpty) ...[
                        _head(context, 'Shop by category', onAll: () => _openList(context, 'All products')),
                        SizedBox(
                          height: 112,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: shop.topCategories.length.clamp(0, 16),
                            separatorBuilder: (_, _) => const SizedBox(width: 14),
                            itemBuilder: (_, i) => _CategoryCircle(shop.topCategories[i]),
                          ),
                        ),
                      ],
                      _row(context, 'Trending now', shop.rows['featured'], flag: 'featured'),
                      _row(context, 'New arrivals', shop.rows['new'], flag: 'new'),
                      _row(context, 'Offers', shop.rows['sale'], flag: 'sale'),
                      _row(context, 'Latest', shop.rows['latest'], sort: 'new'),
                    ],
                  ),
      ),
    );
  }

  void _openList(BuildContext context, String title, {String? flag, String? sort}) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => ProductListScreen(title: title, flag: flag, sort: sort)));

  Widget _head(BuildContext context, String title, {VoidCallback? onAll}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 8, 10),
        child: Row(children: [
          Expanded(child: Text(title, style: Brand.serif(size: 24))),
          if (onAll != null) TextButton(onPressed: onAll, child: const Text('View all ›')),
        ]),
      );

  Widget _row(BuildContext context, String title, List<Json>? items, {String? flag, String? sort}) {
    if (items == null || items.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _head(context, title, onAll: () => _openList(context, title, flag: flag, sort: sort)),
      SizedBox(
        height: 330,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => ProductCard(items[i], width: 170),
        ),
      ),
    ]);
  }
}

class _SearchBox extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Brand.line),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Row(children: [
              Icon(Icons.search_rounded, color: Brand.muted),
              SizedBox(width: 10),
              Text('Search jewellery, cosmetics, perfumes…', style: TextStyle(color: Brand.muted)),
            ]),
          ),
        ),
      );
}

/// Hero slides from ERP > Website Content (image + text), auto-advancing.
class _Hero extends StatefulWidget {
  final List<Json> slides;
  final String shopName;
  final String tagline;
  const _Hero({required this.slides, required this.shopName, required this.tagline});

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  final _page = PageController();
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (widget.slides.length < 2 || !_page.hasClients) return;
      _page.animateToPage((_index + 1) % widget.slides.length,
          duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slides = widget.slides.isEmpty
        ? [
            {
              'sl_eyebrow': 'Online shop',
              'sl_title': widget.shopName,
              'sl_subtitle': widget.tagline.isNotEmpty
                  ? widget.tagline
                  : 'Jewellery, cosmetics, perfumes and gifts — delivered to your door.',
            }
          ]
        : widget.slides;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(children: [
            PageView.builder(
              controller: _page,
              itemCount: slides.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) {
                final s = slides[i];
                return Stack(fit: StackFit.expand, children: [
                  if (Fmt.s(s['sl_image']).isNotEmpty)
                    NetImage(Fmt.s(s['sl_image']))
                  else
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [Brand.green, Brand.greenDark]),
                      ),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [Color(0xAA000000), Color(0x00000000)],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (Fmt.s(s['sl_eyebrow']).isNotEmpty)
                          Text(Fmt.s(s['sl_eyebrow']).toUpperCase(),
                              style: const TextStyle(color: Brand.gold, fontSize: 11, letterSpacing: 2)),
                        const SizedBox(height: 4),
                        FractionallySizedBox(
                          widthFactor: 0.75,
                          child: Text(Fmt.s(s['sl_title']),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Brand.serif(size: 26, color: Colors.white)),
                        ),
                        if (Fmt.s(s['sl_subtitle']).isNotEmpty) ...[
                          const SizedBox(height: 4),
                          FractionallySizedBox(
                            widthFactor: 0.75,
                            child: Text(Fmt.s(s['sl_subtitle']),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ]);
              },
            ),
            if (slides.length > 1)
              Positioned(
                bottom: 8,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    slides.length,
                    (i) => Container(
                      width: i == _index ? 18 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == _index ? Brand.gold : Colors.white54,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _CategoryCircle extends StatelessWidget {
  final Json c;
  const _CategoryCircle(this.c);

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => ProductListScreen(title: Fmt.s(c['cat_name']), category: Fmt.s(c['cat_slug']))),
        ),
        child: SizedBox(
          width: 74,
          child: Column(children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Brand.gold, width: 1.5)),
              padding: const EdgeInsets.all(3),
              child: ClipOval(child: NetImage(Fmt.s(c['cat_image']))),
            ),
            const SizedBox(height: 6),
            Text(Fmt.s(c['cat_name']),
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, height: 1.2)),
          ]),
        ),
      );
}
