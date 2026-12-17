import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api.dart';
import '../core/config.dart';
import '../core/fmt.dart';

class CartLine {
  final int variant;
  String slug;
  String name;
  String variantName;
  double price;
  double mrp;
  String image;
  int qty;
  int max;
  bool cod;
  String? problem; // "Sold out" etc. — the line cannot be ordered
  String? note; // e.g. quantity reduced to stock

  CartLine({
    required this.variant,
    required this.slug,
    required this.name,
    this.variantName = '',
    required this.price,
    this.mrp = 0,
    this.image = '',
    this.qty = 1,
    this.max = AppConfig.maxQty,
    this.cod = true,
  });

  double get total => price * qty;

  Map<String, dynamic> toJson() => {
        'v': variant, 'slug': slug, 'name': name, 'variant': variantName,
        'price': price, 'mrp': mrp, 'image': image, 'q': qty,
      };

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
        variant: Fmt.i(j['v']),
        slug: Fmt.s(j['slug']),
        name: Fmt.s(j['name']),
        variantName: Fmt.s(j['variant']),
        price: Fmt.d(j['price']),
        mrp: Fmt.d(j['mrp']),
        image: Fmt.s(j['image']),
        qty: Fmt.i(j['q']).clamp(1, AppConfig.maxQty),
      );
}

/// Cart kept on the phone (like the website's localStorage cart) and re-priced by POST /api/Store/getCart.
class CartProvider extends ChangeNotifier {
  static const _key = 'mz_cart';
  List<CartLine> lines = [];
  bool refreshing = false;

  int get count => lines.fold(0, (s, l) => s + l.qty);
  List<CartLine> get orderable => lines.where((l) => l.problem == null).toList();
  double get subtotal => orderable.fold(0.0, (s, l) => s + l.total);
  double get mrpTotal => orderable.fold(0.0, (s, l) => s + (l.mrp > l.price ? l.mrp : l.price) * l.qty);
  bool get allCod => orderable.every((l) => l.cod);

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(p.getString(_key) ?? '[]') as List;
      lines = raw.map((e) => CartLine.fromJson(Map<String, dynamic>.from(e))).where((l) => l.variant > 0).toList();
    } catch (_) {
      lines = [];
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(lines.map((l) => l.toJson()).toList()));
  }

  void add(CartLine line) {
    final existing = lines.where((l) => l.variant == line.variant).firstOrNull;
    if (existing != null) {
      existing.qty = (existing.qty + line.qty).clamp(1, existing.max < 1 ? AppConfig.maxQty : existing.max);
    } else {
      lines.add(line);
    }
    _save();
    notifyListeners();
  }

  void setQty(int variant, int qty) {
    final l = lines.where((x) => x.variant == variant).firstOrNull;
    if (l == null) return;
    l.qty = qty.clamp(1, l.max < 1 ? AppConfig.maxQty : l.max);
    l.note = null;
    _save();
    notifyListeners();
  }

  void remove(int variant) {
    lines.removeWhere((l) => l.variant == variant);
    _save();
    notifyListeners();
  }

  void clear() {
    lines = [];
    _save();
    notifyListeners();
  }

  /// Current price / stock for every line; sold-out or removed lines are flagged, qty capped to stock.
  Future<void> refresh() async {
    if (lines.isEmpty || refreshing) return;
    refreshing = true;
    notifyListeners();
    try {
      final r = await Api.post('/api/Store/getCart', {'variants': lines.map((l) => l.variant).toList()});
      final live = <int, Map>{};
      if (r is List) {
        for (final x in r) {
          live[Fmt.i(x['pv_id'])] = x as Map;
        }
      }
      for (final l in lines) {
        final x = live[l.variant];
        l.note = null;
        if (x == null) {
          l.problem = 'No longer available';
          continue;
        }
        l.name = Fmt.s(x['pr_name']);
        l.variantName = Fmt.s(x['pv_name']);
        l.price = Fmt.d(x['pv_price']);
        l.mrp = Fmt.d(x['pv_mrp']);
        if (Fmt.s(x['image']).isNotEmpty) l.image = Fmt.s(x['image']);
        l.slug = Fmt.s(x['pr_slug']);
        l.cod = Fmt.s(x['pr_cod_yn']) != 'N';
        l.max = Fmt.i(x['max_qty']);
        if (Fmt.s(x['available']) != 'Y' || l.max < 1) {
          l.problem = 'Sold out';
        } else {
          l.problem = null;
          if (l.qty > l.max) {
            l.qty = l.max;
            l.note = 'Only ${l.max} available — quantity reduced';
          }
        }
      }
      await _save();
    } catch (_) {
      // keep the saved prices; checkout re-checks on the server anyway
    }
    refreshing = false;
    notifyListeners();
  }
}
