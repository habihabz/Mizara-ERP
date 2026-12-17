import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/cart_provider.dart';
import '../screens/product_screen.dart';


/// Product / category photo from /api/Public/image, with a soft placeholder.
class NetImage extends StatelessWidget {
  final String? file;
  final BoxFit fit;
  const NetImage(this.file, {super.key, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final url = Api.image(file);
    const placeholder = ColoredBox(
      color: Brand.goldLight,
      child: Center(child: Icon(Icons.diamond_outlined, color: Brand.gold, size: 32)),
    );
    if (url.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      placeholder: (_, _) => const ColoredBox(color: Brand.goldLight),
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

/// ₹999  ₹1,299  23% off
class PriceLine extends StatelessWidget {
  final dynamic price;
  final dynamic mrp;
  final double size;
  final bool from;
  const PriceLine({super.key, required this.price, this.mrp, this.size = 15, this.from = false});

  @override
  Widget build(BuildContext context) {
    final off = Fmt.off(price, mrp);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 6,
      children: [
        if (from) Text('from', style: TextStyle(fontSize: size * 0.75, color: Brand.muted)),
        Text(Fmt.money(price), style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: Brand.ink)),
        if (off > 0) ...[
          Text(Fmt.money(mrp),
              style: TextStyle(
                  fontSize: size * 0.8, color: Brand.muted, decoration: TextDecoration.lineThrough)),
          Text('$off% off', style: TextStyle(fontSize: size * 0.8, color: Brand.ok, fontWeight: FontWeight.w600)),
        ],
      ],
    );
  }
}

void openProduct(BuildContext context, String slug, {int? variant}) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => ProductScreen(slug: slug, variant: variant)));
}

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? Brand.red : Brand.greenDark));
}

/// Card used in grids and horizontal rows (fields from vw_ShopProducts).
class ProductCard extends StatelessWidget {
  final Json p;
  final double? width;
  const ProductCard(this.p, {super.key, this.width});

  @override
  Widget build(BuildContext context) {
    final out = Fmt.s(p['pr_in_stock']) != 'Y';
    final many = Fmt.i(p['pr_variant_count']) > 1;
    final from = many && Fmt.d(p['pr_min_price']) < Fmt.d(p['pr_max_price']);
    final off = out ? 0 : Fmt.off(p['pr_price'], p['pr_mrp']);
    final slug = Fmt.s(p['pr_slug']);

    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openProduct(context, slug),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(fit: StackFit.expand, children: [
                  Opacity(opacity: out ? 0.55 : 1, child: NetImage(Fmt.s(p['pr_image']))),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Wrap(spacing: 4, children: [
                      if (out) _badge('Sold out', Brand.ink),
                      if (off > 0) _badge('$off% off', Brand.ok),
                      if (Fmt.s(p['pr_new_arrival_yn']) == 'Y') _badge('New', Brand.gold),
                    ]),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (Fmt.s(p['pr_brand_name']).isNotEmpty)
                      Text(Fmt.s(p['pr_brand_name']).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, letterSpacing: 1, color: Brand.gold)),
                    Text(Fmt.s(p['pr_name']),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, height: 1.25)),
                    const SizedBox(height: 4),
                    PriceLine(
                      price: from ? p['pr_min_price'] : p['pr_price'],
                      mrp: from ? null : p['pr_mrp'],
                      size: 14,
                      from: from,
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (!out && !many)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: SizedBox(
                    width: double.infinity,
                    height: 34,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: EdgeInsets.zero),
                      onPressed: () {
                        context.read<CartProvider>().add(CartLine(
                              variant: Fmt.i(p['pr_variant']),
                              slug: slug,
                              name: Fmt.s(p['pr_name']),
                              price: Fmt.d(p['pr_price']),
                              mrp: Fmt.d(p['pr_mrp']),
                              image: Fmt.s(p['pr_image']),
                            ));
                        toast(context, 'Added to cart');
                      },
                      child: const Text('Add to cart', style: TextStyle(fontSize: 13)),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: SizedBox(
                    width: double.infinity,
                    height: 34,
                    child: TextButton(
                      onPressed: () => openProduct(context, slug),
                      child: Text(out ? 'View' : 'Choose options', style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
      );
}

/// Responsive product grid: 2 columns on phones, more on tablets.
class ProductGrid extends StatelessWidget {
  final List<Json> items;
  final ScrollController? controller;
  final Widget? footer;
  const ProductGrid({super.key, required this.items, this.controller, this.footer});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, c) {
      final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 600 ? 3 : 2);
      final w = (c.maxWidth - 12 * (cols + 1)) / cols;
      return CustomScrollView(
        controller: controller,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate((_, i) => ProductCard(items[i]), childCount: items.length),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                // photo (square) + text block + button
                mainAxisExtent: w + 150,
              ),
            ),
          ),
          if (footer != null) SliverToBoxAdapter(child: footer),
        ],
      );
    });
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.text, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: Brand.gold),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: Brand.serif(size: 24)),
            if (text != null) ...[
              const SizedBox(height: 6),
              Text(text!, textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted)),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ]),
        ),
      );
}
