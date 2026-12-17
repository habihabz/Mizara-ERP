import 'package:flutter/foundation.dart';
import '../core/api.dart';
import '../core/fmt.dart';


/// Catalogue data shared by the screens: shop settings + hero slides, the online category tree
/// and the home-page product rows. Everything comes from the ERP Catalog via /api/Store.
class ShopProvider extends ChangeNotifier {
  Json settings = {};
  List<Json> slides = [];
  List<Json> categories = [];
  Map<String, List<Json>> rows = {}; // featured / new / sale / latest
  bool loading = false;
  String? error;
  DateTime? _loadedAt;

  List<Json> get topCategories {
    final withProducts = categories.where((c) => Fmt.i(c['cat_level']) <= 1 && Fmt.i(c['cat_product_count']) > 0).toList();
    return withProducts.isNotEmpty ? withProducts : categories.where((c) => Fmt.i(c['cat_level']) == 0).toList();
  }

  List<Json> childrenOf(int parent) => categories.where((c) => Fmt.i(c['cat_parent']) == parent).toList();

  Future<void> load({bool force = false}) async {
    if (loading) return;
    if (!force && _loadedAt != null && DateTime.now().difference(_loadedAt!) < const Duration(minutes: 2)) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        Api.get('/api/Public/getSite').catchError((_) => null),
        Api.get('/api/Store/getCategories'),
        Api.get('/api/Store/getProducts', {'flag': 'featured', 'size': 12}).catchError((_) => null),
        Api.get('/api/Store/getProducts', {'flag': 'new', 'size': 12}).catchError((_) => null),
        Api.get('/api/Store/getProducts', {'flag': 'sale', 'size': 12}).catchError((_) => null),
        Api.get('/api/Store/getProducts', {'sort': 'new', 'size': 12}).catchError((_) => null),
      ]);
      final site = results[0];
      if (site is Map) {
        settings = Json.from(site['settings'] ?? {});
        slides = _list(site['slides']).where((s) => Fmt.s(s['sl_image']).isNotEmpty || Fmt.s(s['sl_title']).isNotEmpty).toList();
      }
      categories = _list(results[1]);
      List<Json> items(dynamic r) => r is Map ? _list(r['items']) : <Json>[];
      rows = {
        'featured': items(results[2]),
        'new': items(results[3]),
        'sale': items(results[4]),
        'latest': items(results[5]),
      };
      _loadedAt = DateTime.now();
    } catch (e) {
      error = e.toString();
    }
    loading = false;
    notifyListeners();
  }

  static List<Json> _list(dynamic v) => v is List ? v.map((e) => Json.from(e as Map)).toList() : <Json>[];

  /// One page of products: {meta, items, breadcrumb, categories, brands, facets}.
  Future<Json> products({
    String? category,
    String? q,
    String? sort,
    String? flag,
    bool inStock = false,
    int page = 1,
    int size = 20,
  }) async {
    final r = await Api.get('/api/Store/getProducts', {
      'category': category,
      'q': q,
      'sort': sort,
      'flag': flag,
      'stock': inStock ? '1' : null,
      'page': page,
      'size': size,
    });
    return r is Map ? Json.from(r) : <String, dynamic>{};
  }

  Future<Json> product(String slug) async {
    final r = await Api.get('/api/Store/getProduct', {'slug': slug});
    return Json.from(r as Map);
  }

  Future<List<Json>> suggest(String q) async {
    final r = await Api.get('/api/Store/suggest', {'q': q});
    if (r is List) return _list(r);
    if (r is Map && r['products'] is List) return _list(r['products']);
    return [];
  }
}
