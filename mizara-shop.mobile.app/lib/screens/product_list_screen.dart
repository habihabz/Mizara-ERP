import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/shop_provider.dart';
import '../widgets/common.dart';

/// Product listing for a category, a home row (flag / sort) or a search, with sort, in-stock filter and paging.
class ProductListScreen extends StatefulWidget {
  final String title;
  final String? category;
  final String? flag;
  final String? sort;
  final String? query;
  const ProductListScreen({super.key, required this.title, this.category, this.flag, this.sort, this.query});

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen> {
  static const _sorts = {
    '': 'Recommended',
    'new': 'Newest first',
    'price_asc': 'Price: low to high',
    'price_desc': 'Price: high to low',
    'name': 'Name A–Z',
  };

  final _scroll = ScrollController();
  final List<Json> _items = [];
  late String _sort = widget.sort ?? '';
  bool _inStock = false;
  int _page = 1;
  int _total = 0;
  bool _loading = false;
  String? _error;

  bool get _hasMore => _items.length < _total;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600 && _hasMore && !_loading) _load();
    });
    _load(reset: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _items.clear();
      }
    });
    try {
      final r = await context.read<ShopProvider>().products(
            category: widget.category,
            q: widget.query,
            flag: widget.flag,
            sort: _sort.isEmpty ? null : _sort,
            inStock: _inStock,
            page: _page,
          );
      final items = r['items'] is List ? (r['items'] as List).map((e) => Json.from(e as Map)).toList() : <Json>[];
      _total = Fmt.i((r['meta'] as Map?)?['total']);
      _items.addAll(items);
      _page++;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  void _chooseSort() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Sort by', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          for (final s in _sorts.entries)
            ListTile(
              title: Text(s.value),
              trailing: _sort == s.key ? const Icon(Icons.check_rounded, color: Brand.green) : null,
              onTap: () => Navigator.pop(ctx, s.key),
            ),
        ]),
      ),
    );
    if (picked != null && picked != _sort) {
      _sort = picked;
      _load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, overflow: TextOverflow.ellipsis)),
      body: Column(children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(children: [
            Expanded(
              child: Text(_loading && _items.isEmpty ? 'Loading…' : '$_total products',
                  style: const TextStyle(color: Brand.muted, fontSize: 13)),
            ),
            FilterChip(
              label: const Text('In stock'),
              selected: _inStock,
              onSelected: (v) {
                _inStock = v;
                _load(reset: true);
              },
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.sort_rounded, size: 18),
              label: Text(_sorts[_sort] ?? 'Sort'),
              onPressed: _chooseSort,
            ),
          ]),
        ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_items.isEmpty && _loading) return const Center(child: CircularProgressIndicator(color: Brand.green));
    if (_items.isEmpty && _error != null) {
      return EmptyState(
        icon: Icons.wifi_off_rounded,
        title: 'Could not load products',
        text: _error,
        action: FilledButton(onPressed: () => _load(reset: true), child: const Text('Try again')),
      );
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'Nothing found',
        text: widget.query != null ? 'Try a different word.' : 'Check back soon for new arrivals.',
      );
    }
    return RefreshIndicator(
      color: Brand.green,
      onRefresh: () => _load(reset: true),
      child: ProductGrid(
        items: _items,
        controller: _scroll,
        footer: _hasMore
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator(color: Brand.green)),
              )
            : const SizedBox(height: 24),
      ),
    );
  }
}
