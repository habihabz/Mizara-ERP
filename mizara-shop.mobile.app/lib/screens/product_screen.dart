import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/config.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/cart_provider.dart';
import '../providers/shop_provider.dart';
import '../widgets/common.dart';
import 'shell.dart';

/// Product page: photo gallery, option picker (sold-out combinations dimmed), price, stock, qty, add / buy now.
/// Same rules as the website's product page.
class ProductScreen extends StatefulWidget {
  final String slug;
  final int? variant;
  const ProductScreen({super.key, required this.slug, this.variant});

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _Option {
  final int atId;
  final String name;
  final String type;
  final List<Json> values = [];
  _Option(this.atId, this.name, this.type);
}

class _ProductScreenState extends State<ProductScreen> {
  Json? _d;
  String? _error;
  late List<Json> _variants; // each with 'attrs': {at_id: av_id}
  final List<_Option> _options = [];
  Map<int, int> _sel = {};
  Json? _cur;
  int _qty = 1;
  int _photo = 0;
  final _pager = PageController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await context.read<ShopProvider>().product(widget.slug);
      final p = Json.from(d['product'] as Map);
      _variants = (d['variants'] as List? ?? []).map((e) {
        final v = Json.from(e as Map);
        final attrs = <int, int>{};
        try {
          for (final a in jsonDecode(Fmt.s(v['pv_attrs']).isEmpty ? '[]' : Fmt.s(v['pv_attrs'])) as List) {
            attrs[Fmt.i(a['at'])] = Fmt.i(a['av']);
          }
        } catch (_) {}
        v['attrs'] = attrs;
        return v;
      }).toList();
      _options.clear();
      for (final o in (d['options'] as List? ?? [])) {
        final m = Json.from(o as Map);
        var g = _options.where((x) => x.atId == Fmt.i(m['at_id'])).firstOrNull;
        if (g == null) {
          g = _Option(Fmt.i(m['at_id']), Fmt.s(m['at_name']), Fmt.s(m['at_type']));
          _options.add(g);
        }
        g.values.add(m);
      }
      final want = widget.variant ?? Fmt.i(p['pr_variant']);
      _cur = _variants.where((v) => Fmt.i(v['pv_id']) == want).firstOrNull ?? _variants.firstOrNull;
      _sel = Map<int, int>.from((_cur?['attrs'] as Map<int, int>?) ?? {});
      setState(() => _d = d);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  Map<int, int> _attrs(Json v) => v['attrs'] as Map<int, int>;
  bool _matches(Json v, Map<int, int> s) => _options.every((o) => s[o.atId] == null || _attrs(v)[o.atId] == s[o.atId]);
  Json? _find(Map<int, int> s) => _variants.where((v) => _options.every((o) => _attrs(v)[o.atId] == s[o.atId])).firstOrNull;

  List<String> get _photos {
    final images = (_d!['images'] as List? ?? []).map((e) => Json.from(e as Map)).toList();
    final curId = Fmt.i(_cur?['pv_id']);
    final mine = images.where((i) => Fmt.i(i['pi_variant']) == curId && curId > 0);
    final common = images.where((i) => Fmt.i(i['pi_variant']) == 0);
    final others = images.where((i) => Fmt.i(i['pi_variant']) != 0 && Fmt.i(i['pi_variant']) != curId);
    final list = [...mine, ...common, if (mine.isEmpty && common.isEmpty) ...others];
    return list.map((i) => Fmt.s(i['pi_file'])).toList();
  }

  void _pick(int atId, int avId) {
    setState(() {
      _sel = {..._sel, atId: avId};
      final exact = _find(_sel);
      if (exact != null) {
        _cur = exact;
      } else {
        // keep the choice and move to the nearest available combination that has it
        final near = _variants.where((v) => _attrs(v)[atId] == avId && Fmt.s(v['pv_in_stock']) == 'Y').firstOrNull ??
            _variants.where((v) => _attrs(v)[atId] == avId).firstOrNull;
        if (near != null) {
          _cur = near;
          _sel = Map<int, int>.from(_attrs(near));
        }
      }
      _photo = 0;
      if (_pager.hasClients) _pager.jumpToPage(0);
    });
  }

  bool get _buyable => _cur != null && _find(_sel) != null && Fmt.s(_cur!['pv_in_stock']) == 'Y';
  int get _maxQty {
    final few = Fmt.i(_cur?['pv_few_left']);
    return few > 0 ? few.clamp(1, AppConfig.maxQty) : AppConfig.maxQty;
  }

  void _add({bool buyNow = false}) {
    final p = _d!['product'] as Map;
    context.read<CartProvider>().add(CartLine(
          variant: Fmt.i(_cur!['pv_id']),
          slug: Fmt.s(p['pr_slug']),
          name: Fmt.s(p['pr_name']),
          variantName: Fmt.s(_cur!['pv_name']),
          price: Fmt.d(_cur!['pv_price']),
          mrp: Fmt.d(_cur!['pv_mrp']),
          image: _photos.isNotEmpty ? _photos.first : '',
          qty: _qty,
          max: _maxQty,
          cod: Fmt.s(p['pr_cod_yn']) != 'N',
        ));
    if (buyNow) {
      Shell.goTo(context, 2);
    } else {
      toast(context, 'Added to cart');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.sentiment_dissatisfied_outlined,
          title: _error!.contains('404') || _error!.toLowerCase().contains('not')
              ? 'This product is not available'
              : 'Could not load this product',
          text: 'It may have sold out or been removed.',
          action: FilledButton(onPressed: _load, child: const Text('Try again')),
        ),
      );
    }
    if (_d == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator(color: Brand.green)));
    }

    final p = Json.from(_d!['product'] as Map);
    final photos = _photos;
    final exact = _find(_sel) != null;
    final inStock = Fmt.s(_cur?['pv_in_stock']) == 'Y';
    final few = Fmt.i(_cur?['pv_few_left']);
    final specs = (_d!['specs'] as List? ?? []).map((e) => Json.from(e as Map)).toList();
    final related = (_d!['related'] as List? ?? []).map((e) => Json.from(e as Map)).toList();
    final breadcrumb = (_d!['breadcrumb'] as List? ?? []).map((e) => Json.from(e as Map)).toList();

    String stockText;
    Color stockColor;
    if (!exact) {
      stockText = 'This combination is not available';
      stockColor = Brand.red;
    } else if (!inStock) {
      stockText = 'Sold out';
      stockColor = Brand.red;
    } else if (few > 0) {
      stockText = 'Hurry — only $few left';
      stockColor = Colors.orange.shade800;
    } else {
      stockText = 'In stock';
      stockColor = Brand.ok;
    }

    return Scaffold(
      appBar: AppBar(title: Text(Fmt.s(p['pr_brand_name']), style: Brand.serif(size: 20))),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Brand.line))),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _buyable ? () => _add() : null,
                child: const Text('Add to cart'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Brand.gold, foregroundColor: Brand.ink),
                onPressed: _buyable ? () => _add(buyNow: true) : null,
                child: const Text('Buy now'),
              ),
            ),
          ]),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // gallery
          AspectRatio(
            aspectRatio: 1,
            child: photos.isEmpty
                ? const NetImage(null)
                : Stack(children: [
                    PageView.builder(
                      controller: _pager,
                      itemCount: photos.length,
                      onPageChanged: (i) => setState(() => _photo = i),
                      itemBuilder: (_, i) => InteractiveViewer(child: NetImage(photos[i], fit: BoxFit.contain)),
                    ),
                    if (photos.length > 1)
                      Positioned(
                        bottom: 10,
                        left: 0,
                        right: 0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(
                            photos.length,
                            (i) => Container(
                              width: i == _photo ? 16 : 6,
                              height: 6,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                color: i == _photo ? Brand.green : Brand.line,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Fmt.s(p['pr_name']), style: Brand.serif(size: 26)),
              if (Fmt.s(p['pr_short_desc']).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(Fmt.s(p['pr_short_desc']), style: const TextStyle(color: Brand.muted)),
              ],
              const SizedBox(height: 10),
              PriceLine(price: _cur?['pv_price'] ?? p['pr_price'], mrp: _cur?['pv_mrp'] ?? p['pr_mrp'], size: 22),
              const Text('Inclusive of all taxes', style: TextStyle(fontSize: 11, color: Brand.muted)),
              const SizedBox(height: 14),
              for (final o in _options) _optionPicker(o),
              Text(stockText, style: TextStyle(color: stockColor, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              if (_buyable)
                Row(children: [
                  const Text('Quantity', style: TextStyle(fontWeight: FontWeight.w500)),
                  const SizedBox(width: 12),
                  QtyStepper(
                    qty: _qty.clamp(1, _maxQty),
                    max: _maxQty,
                    onChanged: (q) => setState(() => _qty = q),
                  ),
                ]),
              const SizedBox(height: 16),
              _perks(p),
              const SizedBox(height: 16),
              Text('Description', style: Brand.serif(size: 22)),
              const SizedBox(height: 6),
              Text(
                Fmt.s(p['pr_description']).isNotEmpty
                    ? Fmt.s(p['pr_description'])
                    : (Fmt.s(p['pr_short_desc']).isNotEmpty ? Fmt.s(p['pr_short_desc']) : 'More details coming soon.'),
                style: const TextStyle(height: 1.5),
              ),
              const SizedBox(height: 16),
              Text('Specifications', style: Brand.serif(size: 22)),
              const SizedBox(height: 6),
              _specRow('Brand', Fmt.s(p['pr_brand_name'])),
              _specRow('Category', breadcrumb.map((b) => Fmt.s(b['cat_name'])).join(' › ')),
              for (final s in specs) _specRow(Fmt.s(s['at_name']), Fmt.s(s['spec_values'])),
              _specRow('Variant', Fmt.s(_cur?['pv_name'])),
              _specRow('SKU', Fmt.s(_cur?['pv_sku'])),
            ]),
          ),
          if (related.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
              child: Text('You may also like', style: Brand.serif(size: 24)),
            ),
            SizedBox(
              height: 330,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: related.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => ProductCard(related[i], width: 170),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _optionPicker(_Option o) {
    final chosen = o.values.where((v) => Fmt.i(v['av_id']) == _sel[o.atId]).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: '${o.name}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: Fmt.s(chosen?['av_value']).isEmpty ? 'choose' : Fmt.s(chosen?['av_value'])),
        ])),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: o.values.map((v) {
            final avId = Fmt.i(v['av_id']);
            final s = {..._sel, o.atId: avId};
            final ok = _variants.any((x) => _matches(x, s) && Fmt.s(x['pv_in_stock']) == 'Y');
            final on = _sel[o.atId] == avId;
            final hex = Fmt.s(v['av_color']);
            final isColor = o.type == 'color' && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex);
            if (isColor) {
              return Tooltip(
                message: '${Fmt.s(v['av_value'])}${ok ? '' : ' (sold out)'}',
                child: InkWell(
                  onTap: () => _pick(o.atId, avId),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 36,
                    height: 36,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: on ? Brand.green : Brand.line, width: on ? 2 : 1),
                    ),
                    child: Opacity(
                      opacity: ok ? 1 : 0.35,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(int.parse('FF${hex.substring(1)}', radix: 16)),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }
            return ChoiceChip(
              label: Text(Fmt.s(v['av_value']),
                  style: TextStyle(
                    decoration: ok ? null : TextDecoration.lineThrough,
                    color: ok ? Brand.ink : Brand.muted,
                  )),
              selected: on,
              onSelected: (_) => _pick(o.atId, avId),
            );
          }).toList(),
        ),
      ]),
    );
  }

  Widget _perks(Map p) {
    Widget perk(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(icon, size: 20, color: Brand.green),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          ]),
        );
    final days = Fmt.i(p['pr_return_days']);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Brand.greenLight, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        perk(Icons.local_shipping_outlined, 'Delivery across India'),
        perk(Icons.payments_outlined,
            Fmt.s(p['pr_cod_yn']) != 'N' ? 'Cash on delivery available' : 'Prepaid orders only for this item'),
        perk(Icons.assignment_return_outlined, days > 0 ? 'Easy $days-day returns' : 'This item cannot be returned'),
        perk(Icons.verified_user_outlined, 'Secure payment by UPI, cards & net banking'),
      ]),
    );
  }

  Widget _specRow(String k, String v) {
    if (v.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(k, style: const TextStyle(color: Brand.muted, fontSize: 13))),
        Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
      ]),
    );
  }
}

/// − qty + (also used by the cart).
class QtyStepper extends StatelessWidget {
  final int qty;
  final int max;
  final ValueChanged<int> onChanged;
  const QtyStepper({super.key, required this.qty, required this.max, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(border: Border.all(color: Brand.line), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_rounded, size: 18),
            onPressed: qty > 1 ? () => onChanged(qty - 1) : null,
          ),
          SizedBox(width: 28, child: Text('$qty', textAlign: TextAlign.center)),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_rounded, size: 18),
            onPressed: qty < max ? () => onChanged(qty + 1) : null,
          ),
        ]),
      );
}
