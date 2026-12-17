import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/shop_provider.dart';
import '../widgets/common.dart';
import 'product_list_screen.dart';

/// Search with live suggestions (GET /api/Store/suggest); Enter shows all results.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Json> _suggestions = [];
  bool _loading = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (q.trim().length < 2) {
        setState(() => _suggestions = []);
        return;
      }
      setState(() => _loading = true);
      try {
        final s = await context.read<ShopProvider>().suggest(q.trim());
        if (mounted && _ctrl.text == q) setState(() => _suggestions = s);
      } catch (_) {}
      if (mounted) setState(() => _loading = false);
    });
  }

  void _submit(String q) {
    if (q.trim().isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductListScreen(title: '“${q.trim()}”', query: q.trim())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _ctrl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _submit,
          decoration: InputDecoration(
            hintText: 'Search the shop',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            suffixIcon: _loading
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : null,
          ),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.search_rounded), onPressed: () => _submit(_ctrl.text)),
        ],
      ),
      body: ListView(
        children: [
          for (final p in _suggestions)
            ListTile(
              leading: SizedBox(
                width: 48,
                height: 48,
                child: ClipRRect(borderRadius: BorderRadius.circular(8), child: NetImage(Fmt.s(p['pr_image']))),
              ),
              title: Text(Fmt.s(p['pr_name']), maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(Fmt.s(p['pr_category_name']), style: const TextStyle(fontSize: 12, color: Brand.muted)),
              trailing: Text(Fmt.money(p['pr_price']), style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => openProduct(context, Fmt.s(p['pr_slug'])),
            ),
          if (_suggestions.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.search_rounded, color: Brand.green),
              title: Text('See all results for “${_ctrl.text.trim()}”',
                  style: const TextStyle(color: Brand.green, fontWeight: FontWeight.w600)),
              onTap: () => _submit(_ctrl.text),
            ),
        ],
      ),
    );
  }
}
