import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/api_service.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import 'scan_screen.dart';

/// "Align" a product photo: turn it upright (camera orientation), crop the centre square, scale to 1200 × 1200 JPEG,
/// so every product photo has the same shape and size. Runs off the UI thread; returns the original bytes on failure.
Uint8List _alignPhoto(Uint8List bytes) => _align(bytes, false);

/// Photos from a brand website: the whole photo fitted on a white 1200 × 1200 square (not cropped).
Uint8List _alignFit(Uint8List bytes) => _align(bytes, true);

Uint8List _align(Uint8List bytes, bool fit) {
  try {
    if (fit) {
      final d = img.decodeImage(bytes);
      if (d == null) return bytes;
      final side0 = d.width > d.height ? d.width : d.height;
      final out = side0 > 1200 ? 1200 : side0;
      final k = out / side0;
      final w = (d.width * k).round().clamp(1, out), h = (d.height * k).round().clamp(1, out);
      final resized = img.copyResize(d, width: w, height: h, interpolation: img.Interpolation.average);
      final canvas = img.Image(width: out, height: out, numChannels: 3);
      img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(canvas, resized, dstX: (out - w) ~/ 2, dstY: (out - h) ~/ 2);
      return Uint8List.fromList(img.encodeJpg(canvas, quality: 90));
    }
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    final upright = img.bakeOrientation(decoded);
    final side = upright.width < upright.height ? upright.width : upright.height;
    final square = img.copyCrop(upright,
        x: (upright.width - side) ~/ 2, y: (upright.height - side) ~/ 2, width: side, height: side);
    final out = side > 1200 ? img.copyResize(square, width: 1200, height: 1200, interpolation: img.Interpolation.average) : square;
    return Uint8List.fromList(img.encodeJpg(out, quality: 88));
  } catch (_) {
    return bytes;
  }
}


/// Product Photos (key item_photos): every Qbizo item with its photo count (photos are kept in the ERP and added to the
/// item's online-shop product). Opens on the items without a photo; Scan product → camera → each confirmed photo is
/// aligned and added. Same data as the web page Offline ERP > Product Photos.
class ItemPhotosScreen extends StatefulWidget {
  const ItemPhotosScreen({super.key});

  @override
  State<ItemPhotosScreen> createState() => _ItemPhotosScreenState();
}

class _ItemPhotosScreenState extends State<ItemPhotosScreen> {
  bool _loading = true;
  String? _error;
  List<QbizoRow> _items = [];
  Map<int, Map<String, dynamic>> _counts = {};
  String _show = 'without';
  bool _inStock = true;
  String _q = '';
  String _group = ''; // Qbizo group: the shop keeps a group's items side by side
  String _base = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _base = await StorageService.getServerUrl();
      final results = await Future.wait([
        QbizoApi.rows('photoItems', const {}),
        ApiService.post('/api/ItemPhoto/getItemPhotoCounts', body: const {}),
      ]);
      _items = results[0] as List<QbizoRow>;
      final res = results[1] as dynamic;
      if (res.statusCode == 403) throw const QbizoNoAccess();
      final list = (jsonDecode(res.body) as List?) ?? const [];
      _counts = {for (final c in list) Fmt.toInt(c['item']): Map<String, dynamic>.from(c as Map)};
    } on QbizoNoAccess {
      _error = 'Your role does not have Product Photos (or cannot read the shop till).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  int _photos(QbizoRow i) {
    final c = _counts[Fmt.toInt(i['item_id'])];
    if (c == null) return 0;
    final own = Fmt.toInt(c['photos']), shop = Fmt.toInt(c['shop_photos']);
    return own > shop ? own : shop;
  }

  String? _main(QbizoRow i) {
    final f = _counts[Fmt.toInt(i['item_id'])]?['main_file'];
    return f == null || '$f'.isEmpty ? null : '$f';
  }

  List<QbizoRow> get _base0 => _items
      .where((i) => (!_inStock || Fmt.toDouble(i['stock']) > 0) && (_group.isEmpty || Fmt.str(i['item_group']) == _group))
      .toList()
    ..sort((a, b) {
      final g = Fmt.str(a['item_group']).compareTo(Fmt.str(b['item_group']));
      return g != 0 ? g : Fmt.str(a['item']).compareTo(Fmt.str(b['item']));
    });

  /// Group picker: every group with how many of its items still need a photo.
  Future<void> _pickGroup() async {
    final need = <String, int>{}, all = <String, int>{};
    for (final i in _items.where((i) => !_inStock || Fmt.toDouble(i['stock']) > 0)) {
      final g = Fmt.str(i['item_group']);
      if (g.isEmpty) continue;
      all[g] = (all[g] ?? 0) + 1;
      if (_photos(i) == 0) need[g] = (need[g] ?? 0) + 1;
    }
    final groups = all.keys.toList()..sort();
    var filter = '';
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final shown = groups.where((g) => g.toLowerCase().contains(filter.toLowerCase())).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.75,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: TextField(
                    autofocus: false,
                    decoration: InputDecoration(
                        hintText: 'Find a group', prefixIcon: const Icon(Icons.search_rounded), isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                    onChanged: (v) => set(() => filter = v),
                  ),
                ),
                ListTile(dense: true, title: const Text('All groups'), onTap: () => Navigator.pop(ctx, '')),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, n) {
                      final g = shown[n];
                      return ListTile(
                        dense: true,
                        selected: g == _group,
                        title: Text(g),
                        trailing: Text('${need[g] ?? 0} of ${all[g]} need a photo',
                            style: TextStyle(fontSize: 11, color: (need[g] ?? 0) > 0 ? AppTheme.danger : AppTheme.textSecondary)),
                        onTap: () => Navigator.pop(ctx, g),
                      );
                    },
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
    if (picked != null && mounted) setState(() => _group = picked);
  }

  List<QbizoRow> get _filtered {
    final q = _q.trim().toLowerCase();
    return _base0.where((i) {
      final has = _photos(i) > 0;
      if (_show == 'without' && has) return false;
      if (_show == 'with' && !has) return false;
      return q.isEmpty || '${i['item']} ${i['code']} ${i['barcode'] ?? ''} ${i['brand']}'.toLowerCase().contains(q);
    }).toList();
  }

  /// Camera scan → the item (exact code / barcode in the list, else Qbizo item search) → its photos, camera opens at once.
  Future<void> _scan() async {
    final code = await ScanScreen.open(context);
    if (code == null || code.trim().isEmpty || !mounted) return;
    final c = code.trim().toLowerCase();
    QbizoRow? hit;
    for (final i in _items) {
      if (Fmt.str(i['code']).toLowerCase() == c || Fmt.str(i['barcode']).toLowerCase() == c) {
        hit = i;
        break;
      }
    }
    if (hit == null) {
      try {
        final found = await QbizoApi.rows('itemSearch', {'q': code.trim(), 'limit': 5});
        final exact = found.where((r) => Fmt.toInt(r['match_rank']) == 0).toList();
        final pick = exact.isNotEmpty ? exact.first : (found.length == 1 ? found.first : null);
        if (pick != null) {
          final id = Fmt.toInt(pick['item_id']);
          hit = _items.firstWhere((i) => Fmt.toInt(i['item_id']) == id, orElse: () => pick);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    if (hit == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No item with code or barcode $code'), behavior: SnackBarBehavior.floating));
      return;
    }
    _openItem(hit, camera: true);
  }

  Future<void> _openItem(QbizoRow item, {bool camera = false}) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemPhotoScreen(item: item, startCamera: camera)));
    // counts may have changed
    try {
      final res = await ApiService.post('/api/ItemPhoto/getItemPhotoCounts', body: const {});
      final list = (jsonDecode(res.body) as List?) ?? const [];
      if (mounted) setState(() => _counts = {for (final c in list) Fmt.toInt(c['item']): Map<String, dynamic>.from(c as Map)});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final base = _base0;
    final withPhoto = base.where((i) => _photos(i) > 0).length;
    final list = _filtered;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Product Photos'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _items.isEmpty ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner_rounded),
        label: const Text('Scan product'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          itemCount: 1 + list.length,
          itemBuilder: (_, n) {
            if (n > 0) return _row(list[n - 1]);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!_loading && _error == null && base.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF07533D), Color(0xFF043325)]),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${base.length - withPhoto} without a photo',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                        Text('$withPhoto of ${base.length} items have one${_inStock ? ' (in stock)' : ''}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
                    ),
                    Text('${base.isEmpty ? 0 : (withPhoto * 100 / base.length).round()}%',
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                  ]),
                ),
              const SizedBox(height: 10),
              TextField(
                decoration: InputDecoration(
                  hintText: 'Search name, code or barcode',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final e in const {'without': 'Without photo', 'with': 'With photo', 'all': 'All'}.entries)
                  ChoiceChip(label: Text(e.value), selected: _show == e.key, onSelected: (_) => setState(() => _show = e.key)),
                FilterChip(label: const Text('In stock'), selected: _inStock, onSelected: (v) => setState(() => _inStock = v)),
                InputChip(
                  avatar: const Icon(Icons.category_outlined, size: 16),
                  label: Text(_group.isEmpty ? 'Group: all' : _group, overflow: TextOverflow.ellipsis),
                  selected: _group.isNotEmpty,
                  onPressed: _pickGroup,
                  onDeleted: _group.isEmpty ? null : () => setState(() => _group = ''),
                ),
              ]),
              const SizedBox(height: 8),
              if (_loading && _items.isEmpty)
                const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.danger)),
                )
              else if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Nothing here.', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
                ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _row(QbizoRow i) {
    final n = _photos(i);
    final main = _main(i);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
      child: ListTile(
        onTap: () => _openItem(i),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 48,
            height: 48,
            child: main != null
                ? Image.network('$_base/api/Public/image/${Uri.encodeComponent(main)}', fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
                : Container(
                    color: n > 0 ? const Color(0xFFF6F4EF) : const Color(0xFFFDECEC),
                    child: Icon(n > 0 ? Icons.shopping_bag_outlined : Icons.photo_camera_outlined,
                        color: n > 0 ? const Color(0xFFCFA86E) : AppTheme.danger),
                  ),
          ),
        ),
        title: Text(Fmt.str(i['item']).trim(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        subtitle: Text(
            '${Fmt.str(i['code'])}${Fmt.str(i['barcode']).isEmpty ? '' : ' · ${Fmt.str(i['barcode'])}'}${Fmt.str(i['item_group']).isEmpty ? '' : ' · ${Fmt.str(i['item_group'])}'} · stock ${Fmt.qty(i['stock'])}',
            style: const TextStyle(fontSize: 11)),
        trailing: n > 0
            ? Chip(label: Text('$n'), visualDensity: VisualDensity.compact)
            : IconButton(
                tooltip: 'Take photos',
                icon: const Icon(Icons.add_a_photo_rounded, color: AppTheme.primary),
                onPressed: () => _openItem(i, camera: true),
              ),
      ),
    );
  }
}

/// One item's photos: take photos (camera, one after another), add from the gallery, view full screen, main, delete.
class ItemPhotoScreen extends StatefulWidget {
  final QbizoRow item;
  final bool startCamera;
  const ItemPhotoScreen({super.key, required this.item, this.startCamera = false});

  @override
  State<ItemPhotoScreen> createState() => _ItemPhotoScreenState();
}

class _ItemPhotoScreenState extends State<ItemPhotoScreen> {
  final _picker = ImagePicker();
  bool _loading = true;
  int _uploading = 0;
  List<Map<String, dynamic>> _photos = [];
  List<Map<String, dynamic>> _shop = [];
  String _base = '';

  QbizoRow get _i => widget.item;

  @override
  void initState() {
    super.initState();
    // The browser version (iPhone Safari) only opens the camera from a tap, so it waits for "Take photos" there.
    _load().then((_) {
      if (widget.startCamera && mounted && !kIsWeb) _cameraLoop();
    });
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _base = await StorageService.getServerUrl();
      final res = await ApiService.post('/api/ItemPhoto/getItemPhotos', body: {'item': Fmt.toInt(_i['item_id'])});
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      _photos = ((j['photos'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      _shop = ((j['shop'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      _toast('Could not load the photos');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));
  }

  String _url(String f) => '$_base/api/Public/image/${Uri.encodeComponent(f)}';

  /// Aligns and uploads photos; true when at least one was added.
  Future<bool> _upload(List<XFile> files, {bool fit = false}) async {
    if (files.isEmpty) return false;
    final room = 12 - _photos.length;
    if (room <= 0) {
      _toast('This item already has 12 photos. Delete one first.');
      return false;
    }
    final take = files.take(room).toList();
    setState(() => _uploading = take.length);
    try {
      final parts = <({List<int> bytes, String filename})>[];
      for (var n = 0; n < take.length; n++) {
        final aligned = await compute(fit ? _alignFit : _alignPhoto, await take[n].readAsBytes());
        parts.add((bytes: aligned, filename: 'photo_$n.jpg'));
      }
      final res = await ApiService.uploadFiles('/api/ItemPhoto/uploadItemPhotos', files: parts, fields: {
        'item': '${Fmt.toInt(_i['item_id'])}',
        'code': Fmt.str(_i['code']),
        'name': Fmt.str(_i['item']),
        'barcode': Fmt.str(_i['barcode']),
      });
      final list = res.statusCode == 200 ? (jsonDecode(res.body) as List) : const [];
      final ok = list.where((r) => Fmt.toInt(r['id']) > 0).length;
      final bad = list.where((r) => Fmt.toInt(r['id']) <= 0).map((r) => Fmt.str(r['message'])).toList();
      if (res.statusCode != 200) _toast('Could not upload (${res.statusCode})');
      if (bad.isNotEmpty) _toast(bad.join(' · '));
      final shop = list.map((r) => Fmt.str(r['shop'])).firstWhere((s) => s.isNotEmpty, orElse: () => '');
      if (shop.isNotEmpty) _toast(shop);
      await _load();
      return ok > 0;
    } catch (_) {
      _toast('Could not upload the photo. Check the connection and try again.');
      return false;
    } finally {
      if (mounted) setState(() => _uploading = 0);
    }
  }

  /// Camera → confirm → aligned and added → "Take another?" until Done or the camera is closed.
  Future<void> _cameraLoop() async {
    while (mounted) {
      final shot = await _picker.pickImage(source: ImageSource.camera, maxWidth: 2400, maxHeight: 2400, imageQuality: 92);
      if (shot == null || !mounted) return;
      final added = await _upload([shot]);
      if (!mounted) return;
      if (kIsWeb) {
        // a browser opens the camera only straight from a tap: tap "Take photos" again for the next one
        _toast(added ? 'Photo added (${_photos.length}). Tap Take photos for another.' : 'Photo not added');
        return;
      }
      final again = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(added ? 'Photo added' : 'Photo not added'),
          content: Text('${Fmt.str(_i['item']).trim()} now has ${_photos.length} photo${_photos.length == 1 ? '' : 's'}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Done')),
            FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.photo_camera_rounded), label: const Text('Take another')),
          ],
        ),
      );
      if (again != true) return;
    }
  }

  Future<void> _gallery() async {
    final files = await _picker.pickMultiImage(maxWidth: 2400, maxHeight: 2400, imageQuality: 92);
    if (files.isNotEmpty) {
      final ok = await _upload(files);
      if (ok) _toast('Photos added');
    }
  }

  /// Photo from a brand website: paste the image address (long-press the photo → Copy image address).
  Future<void> _fromLink() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Photo from a web link'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text("Open the product on the brand's website (or tap Search), long-press the photo → Copy image address, and paste it here.",
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          const SizedBox(height: 10),
          TextField(
              controller: ctrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'https://…/product.jpg', border: OutlineInputBorder(), isDense: true)),
        ]),
        actions: [
          TextButton.icon(
              onPressed: () => launchUrl(
                  Uri.parse('https://www.google.com/search?tbm=isch&q=${Uri.encodeComponent('${Fmt.str(_i['item']).trim()} official product')}'),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.search_rounded),
              label: const Text('Search')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Add photo')),
        ],
      ),
    );
    if (url == null || url.isEmpty || !mounted) return;
    setState(() => _uploading = 1);
    try {
      final res = await ApiService.post('/api/ItemPhoto/fetchImage', body: {'url': url});
      if (res.statusCode != 200) {
        String m = 'Could not download the image';
        try {
          m = Fmt.str((jsonDecode(res.body) as Map)['message']);
        } catch (_) {}
        setState(() => _uploading = 0);
        _toast(m);
        return;
      }
      final ok = await _upload([XFile.fromData(res.bodyBytes, name: 'web.jpg')], fit: true);
      if (ok) _toast('Photo added');
    } catch (_) {
      if (mounted) setState(() => _uploading = 0);
      _toast('Could not download the image');
    }
  }

  Future<void> _setMain(Map<String, dynamic> p) async {
    final res = await ApiService.post('/api/ItemPhoto/setItemPhotoMain', body: {'id': Fmt.toInt(p['ip_id'])});
    if (res.statusCode == 200) await _load();
  }

  /// Deletes a shop product photo (e.g. a customer's photo found online) so the brand photo can be added instead.
  Future<void> _deleteShop(Map<String, dynamic> s) async {
    final last = _photos.length + _shop.length <= 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this shop photo?'),
        content: Text(last
            ? 'It is the only photo: the product is hidden from the online shop until you add a new one.'
            : 'It is removed from the online shop product.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final res = await ApiService.post('/api/ItemPhoto/deleteItemShopPhoto', body: {'id': Fmt.toInt(s['pi_id'])});
    String msg = 'Could not delete the photo';
    if (res.statusCode == 200) {
      try {
        final j = jsonDecode(res.body) as Map;
        msg = Fmt.toInt(j['id']) > 0 ? 'Photo deleted' : Fmt.str(j['message']);
      } catch (_) {}
    }
    _toast(msg);
    await _load();
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text('It is removed from the online shop product too.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final res = await ApiService.post('/api/ItemPhoto/deleteItemPhoto', body: {'id': Fmt.toInt(p['ip_id'])});
    if (res.statusCode == 200) {
      _toast('Photo deleted');
      await _load();
    } else {
      _toast('Could not delete the photo');
    }
  }

  void _view(List<String> files, int start) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => _PhotoViewer(urls: files.map(_url).toList(), start: start)),
      );

  @override
  Widget build(BuildContext context) {
    final all = [..._photos.map((p) => Fmt.str(p['ip_file'])), ..._shop.map((s) => Fmt.str(s['pi_file']))];
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(Fmt.str(_i['item']).trim(), overflow: TextOverflow.ellipsis)),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _uploading > 0 ? null : _cameraLoop,
                icon: const Icon(Icons.photo_camera_rounded),
                label: const Text('Take photos'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _uploading > 0 ? null : _gallery,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Gallery'),
            ),
            const SizedBox(width: 4),
            IconButton.outlined(
              tooltip: 'From web link (brand website)',
              onPressed: _uploading > 0 ? null : _fromLink,
              icon: const Icon(Icons.link_rounded),
            ),
          ]),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              [
                Fmt.str(_i['code']),
                if (Fmt.str(_i['barcode']).isNotEmpty) Fmt.str(_i['barcode']),
                Fmt.str(_i['category']),
                'stock ${Fmt.qty(_i['stock'])}',
                if (_i['sell_price'] != null) Fmt.money(_i['sell_price']),
              ].join(' · '),
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 4),
            const Text('Each photo is turned upright, cropped to the centre square and saved at 1200 px. Up to 12 photos.',
                style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
            if (_uploading > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text('Adding $_uploading photo${_uploading == 1 ? '' : 's'}…'),
                ]),
              ),
            const SizedBox(height: 12),
            if (_loading && _photos.isEmpty)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else ...[
              Text('PHOTOS (${_photos.length})',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppTheme.textSecondary, letterSpacing: .5)),
              const SizedBox(height: 8),
              if (_photos.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('No photo yet. Tap Take photos.', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
                )
              else
                GridView.count(
                  crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [
                    for (var n = 0; n < _photos.length; n++)
                      _tile(_photos[n], n == 0, () => _view(all, n)),
                  ],
                ),
              if (_shop.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text('ON THE SHOP PRODUCT',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppTheme.textSecondary, letterSpacing: .5)),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [
                    for (var n = 0; n < _shop.length; n++)
                      GestureDetector(
                        onTap: () => _view(all, _photos.length + n),
                        onLongPress: () => _deleteShop(_shop[n]),
                        child: Stack(fit: StackFit.expand, children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(_url(Fmt.str(_shop[n]['pi_file'])), fit: BoxFit.cover),
                          ),
                          Positioned(
                            right: 2,
                            top: 2,
                            child: IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              iconSize: 18,
                              tooltip: 'Delete from the shop product',
                              onPressed: () => _deleteShop(_shop[n]),
                              icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
                            ),
                          ),
                        ]),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> p, bool main, VoidCallback onTap) => Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: main ? AppTheme.primary : AppTheme.border, width: main ? 2 : 1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Image.network(_url(Fmt.str(p['ip_file'])), fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
              ),
            ),
          ),
          if (main)
            Positioned(
              left: 4,
              top: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(6)),
                child: const Text('Main', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
              ),
            ),
          Positioned(
            right: 0,
            top: 0,
            child: PopupMenuButton<String>(
              icon: Container(
                decoration: const BoxDecoration(color: Colors.white70, shape: BoxShape.circle),
                child: const Icon(Icons.more_vert, size: 18),
              ),
              onSelected: (v) => v == 'main' ? _setMain(p) : _delete(p),
              itemBuilder: (_) => [
                if (!main) const PopupMenuItem(value: 'main', child: Text('Make main photo')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ),
        ],
      );
}

/// Full-screen photos: swipe between them, pinch to zoom.
/// Photos of one Qbizo item for the Items & Stock detail: a row of thumbnails (tap = full screen) and an
/// "Add photos" tile that opens [ItemPhotoScreen]. Hidden while loading; shows only the add tile when there are none.
class ItemPhotoStrip extends StatefulWidget {
  final QbizoRow item; // item_id, code, item, barcode, category, stock, sell_price
  const ItemPhotoStrip({super.key, required this.item});

  @override
  State<ItemPhotoStrip> createState() => _ItemPhotoStripState();
}

class _ItemPhotoStripState extends State<ItemPhotoStrip> {
  List<String> _files = [];
  String _base = '';
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _base = await StorageService.getServerUrl();
      final res = await ApiService.post('/api/ItemPhoto/getItemPhotos', body: {'item': Fmt.toInt(widget.item['item_id'])});
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        _files = [
          ...((j['photos'] as List?) ?? const []).map((e) => Fmt.str((e as Map)['ip_file'])),
          ...((j['shop'] as List?) ?? const []).map((e) => Fmt.str((e as Map)['pi_file'])),
        ].where((f) => f.isNotEmpty).toList();
      }
    } catch (_) {}
    if (mounted) setState(() => _loaded = true);
  }

  String _url(String f) => '$_base/api/Public/image/${Uri.encodeComponent(f)}';

  Future<void> _manage() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemPhotoScreen(item: widget.item)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        height: 112,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (var n = 0; n < _files.length; n++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => _PhotoViewer(urls: _files.map(_url).toList(), start: n))),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(_url(_files[n]), width: 112, height: 112, fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                            width: 112, color: AppTheme.border, child: const Icon(Icons.broken_image_outlined))),
                  ),
                ),
              ),
            InkWell(
              onTap: _manage,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 112,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
                  color: AppTheme.primary.withValues(alpha: 0.05),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(_files.isEmpty ? Icons.add_a_photo_outlined : Icons.photo_library_outlined, color: AppTheme.primary),
                  const SizedBox(height: 6),
                  Text(_files.isEmpty ? 'Add photos' : 'Photos (${_files.length})',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primary)),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoViewer extends StatelessWidget {
  final List<String> urls;
  final int start;
  const _PhotoViewer({required this.urls, required this.start});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: PageView.builder(
          controller: PageController(initialPage: start),
          itemCount: urls.length,
          itemBuilder: (_, n) => InteractiveViewer(
            maxScale: 5,
            child: Center(child: Image.network(urls[n], fit: BoxFit.contain)),
          ),
        ),
      );
}
