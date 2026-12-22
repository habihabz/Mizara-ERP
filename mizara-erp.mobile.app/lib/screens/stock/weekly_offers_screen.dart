import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../items/item_detail_screen.dart';
import 'offer_picker.dart';

/// Weekly Offer Picker: from the stock in hand (Qbizo "ageing"), the items of each group that can take this week's
/// offer % without going below the purchase price, ranked by age, slow selling, stock value and margin.
class WeeklyOffersScreen extends StatefulWidget {
  const WeeklyOffersScreen({super.key});

  @override
  State<WeeklyOffersScreen> createState() => _WeeklyOffersScreenState();
}

class _WeeklyOffersScreenState extends State<WeeklyOffersScreen> {
  double _pct = 30;
  double _keep = 5;
  double _upTo = 50; // leave items that can take this bigger offer for that week (0 = no)
  int _perGroup = 10;
  bool _byCategory = true; // pick the best of each category (else of each item group)
  int _minAge = 30;
  String _category = '';
  String _show = 'picks'; // picks | eligible | lower

  bool _loading = true;
  String? _error;
  List<QbizoRow> _rows = [];
  List<String> _categories = [];
  List<OfferItem> _all = [];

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
      _rows = await QbizoApi.rows('ageing', {});
      _categories = _rows.map(OfferPicker.catOf).toSet().toList()..sort();
      if (!_categories.contains(_category)) _category = '';
    } on QbizoNoAccess {
      _error = 'Your role cannot read the shop till (needs an Offline ERP menu).';
    } on QbizoSignedOut {
      _error = null;
    } on QbizoFailed catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not reach the server. Pull down to try again.';
    }
    _rescore();
    if (mounted) setState(() => _loading = false);
  }

  void _rescore() => _all = OfferPicker.score(
    _rows,
    offerPct: _pct,
    keepPct: _keep,
    upTo: _upTo,
    perGroup: _perGroup,
    byCategory: _byCategory,
    minAge: _minAge,
    category: _category,
  );

  void _set(VoidCallback f) => setState(() {
    f();
    _rescore();
  });

  List<OfferItem> get _view {
    final list = _show == 'picks'
        ? _all.where((i) => i.pick > 0).toList()
        : _show == 'eligible'
        ? _all.where((i) => i.eligible).toList()
        : _show == 'bigger'
        ? _all.where((i) => i.bigger).toList()
        : _all.where((i) => i.maxOffExact < _pct / 100 && i.maxOff >= 5).toList();
    list.sort((a, b) {
      final c = a.group.compareTo(b.group);
      if (c != 0) return c;
      final p = (a.pick == 0 ? 99 : a.pick).compareTo(b.pick == 0 ? 99 : b.pick);
      return p != 0 ? p : b.score.compareTo(a.score);
    });
    return list;
  }

  /// A new offer %: the "leave for a bigger offer" level moves to offer + 20 (none above 80), like the web page.
  void _setPct(double p) {
    _pct = p;
    _upTo = p + 20 <= 80 ? p + 20 : 0;
    if (_show == 'bigger' && _upTo == 0) _show = 'picks';
  }

  String get _pctText => _pct == _pct.roundToDouble() ? _pct.toStringAsFixed(0) : _pct.toString();

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final header = _header();
    final picks = _all.where((i) => i.pick > 0).toList();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Weekly Offer Picker'),
        actions: [
          IconButton(
            tooltip: 'Copy the offer list',
            icon: const Icon(Icons.copy_rounded),
            onPressed: picks.isEmpty ? null : _copy,
          ),
          IconButton(
            tooltip: 'Send on WhatsApp',
            icon: const Icon(Icons.chat_rounded),
            onPressed: picks.isEmpty
                ? null
                : () => launchUrl(
                    Uri.parse('https://wa.me/?text=${Uri.encodeComponent(OfferPicker.listText(_all, _pct))}'),
                    mode: LaunchMode.externalApplication,
                  ),
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: 1 + view.length,
          itemBuilder: (_, i) {
            if (i == 0) return header;
            final it = view[i - 1];
            final newGroup = i == 1 || view[i - 2].group != it.group;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (newGroup)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
                    child: Text(
                      it.group,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                _item(it),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: OfferPicker.listText(_all, _pct)));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Offer list copied'), behavior: SnackBarBehavior.floating));
  }

  Widget _chipRow(String title, List<Widget> chips) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: c)],
          ),
        ),
      ],
    ),
  );

  Future<void> _customPct() async {
    final ctl = TextEditingController(text: _pctText);
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Offer %'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: '% off'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(ctl.text.trim())),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (v != null && v >= 1 && v <= 90) _set(() => _setPct(v));
  }

  Widget _header() {
    const pcts = [10.0, 15.0, 20.0, 25.0, 30.0, 40.0, 50.0];
    final picks = _all.where((i) => i.pick > 0).toList();
    final eligible = _all.where((i) => i.eligible).length;
    final lower = _all.where((i) => i.maxOffExact < _pct / 100 && i.maxOff >= 5).length;
    final bigger = _all.where((i) => i.bigger).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _chipRow('Pick from each', [
          ChoiceChip(
            label: const Text('Category'),
            selected: _byCategory,
            onSelected: (_) => _set(() {
              _byCategory = true;
              _perGroup = 10;
            }),
          ),
          ChoiceChip(
            label: const Text('Group'),
            selected: !_byCategory,
            onSelected: (_) => _set(() {
              _byCategory = false;
              _perGroup = 3;
            }),
          ),
        ]),
        _chipRow('This week\'s offer', [
          for (final p in pcts)
            ChoiceChip(
              label: Text('${p.toStringAsFixed(0)}%'),
              selected: _pct == p,
              onSelected: (_) => _set(() => _setPct(p)),
            ),
          ChoiceChip(
            label: Text(pcts.contains(_pct) ? 'Other…' : '$_pctText%'),
            selected: !pcts.contains(_pct),
            onSelected: (_) => _customPct(),
          ),
        ]),
        _chipRow('Leave for a bigger offer (items that can take it)', [
          ChoiceChip(label: const Text('No'), selected: _upTo <= _pct, onSelected: (_) => _set(() => _upTo = 0)),
          for (final u in const [20.0, 25.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0])
            if (u > _pct)
              ChoiceChip(
                label: Text('${u.toStringAsFixed(0)}%+'),
                selected: _upTo == u,
                onSelected: (_) => _set(() => _upTo = u),
              ),
        ]),
        _chipRow('Keep at least (profit after the offer)', [
          for (final k in const [0.0, 5.0, 10.0, 15.0])
            ChoiceChip(
              label: Text(k == 0 ? 'Cost price' : '${k.toStringAsFixed(0)}%'),
              selected: _keep == k,
              onSelected: (_) => _set(() => _keep = k),
            ),
        ]),
        _chipRow('Stock older than', [
          for (final a in const [0, 15, 30, 60, 90, 180])
            ChoiceChip(
              label: Text(a == 0 ? 'Any age' : '$a days'),
              selected: _minAge == a,
              onSelected: (_) => _set(() => _minAge = a),
            ),
        ]),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('$_category|${_categories.length}'),
                initialValue: _category,
                isExpanded: true,
                isDense: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All categories', overflow: TextOverflow.ellipsis),
                  ),
                  for (final c in _categories)
                    DropdownMenuItem(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _set(() => _category = v ?? ''),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _byCategory ? 'Per category' : 'Per group',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _perGroup > 1 ? () => _set(() => _perGroup--) : null,
              icon: const Icon(Icons.remove_circle_outline_rounded),
            ),
            Text('$_perGroup', style: const TextStyle(fontWeight: FontWeight.w800)),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _perGroup < 50 ? () => _set(() => _perGroup++) : null,
              icon: const Icon(Icons.add_circle_outline_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading && _rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.danger),
            ),
          )
        else ...[
          _summary(picks),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('★ Picks (${picks.length})'),
                selected: _show == 'picks',
                onSelected: (_) => setState(() => _show = 'picks'),
              ),
              ChoiceChip(
                label: Text('Can take $_pctText% ($eligible)'),
                selected: _show == 'eligible',
                onSelected: (_) => setState(() => _show = 'eligible'),
              ),
              ChoiceChip(
                label: Text('Smaller offer only ($lower)'),
                selected: _show == 'lower',
                onSelected: (_) => setState(() => _show = 'lower'),
              ),
              if (_upTo > _pct)
                ChoiceChip(
                  label: Text('Kept for ${_upTo.toStringAsFixed(0)}%+ ($bigger)'),
                  selected: _show == 'bigger',
                  onSelected: (_) => setState(() => _show = 'bigger'),
                ),
            ],
          ),
          if (_view.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'No items here. Try a smaller offer, a lower "Keep at least" or younger stock.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ),
        ],
      ],
    );
  }

  Widget _summary(List<OfferItem> picks) {
    final cost = picks.fold(0.0, (s, i) => s + i.stockCost);
    final offer = picks.fold(0.0, (s, i) => s + i.offerStock);
    final profit = picks.fold(0.0, (s, i) => s + i.profitStock);
    final groups = picks.map((i) => i.group).toSet().length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF07533D), Color(0xFF043325)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${picks.length} items for $_pctText% off',
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  'from $groups ${_byCategory ? 'categories' : 'groups'} · stock at cost ${Fmt.money(cost, compact: true)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text('At offer price', style: TextStyle(color: Colors.white70, fontSize: 11)),
              Text(
                Fmt.money(offer, compact: true),
                style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
              ),
              Text(
                'profit ${Fmt.money(profit, compact: true)}',
                style: const TextStyle(color: Color(0xFFCFA86E), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _item(OfferItem i) {
    final m = i.marginAfter;
    final lastSale = Fmt.str(i.row['last_sale']);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: i.pick > 0 ? const Color(0xFFCFA86E) : AppTheme.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ItemDetailScreen(itemId: Fmt.toInt(i.row['item_id']), title: i.name),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (i.pick > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 6, top: 1),
                      child: Text(
                        '★${i.pick}',
                        style: const TextStyle(color: Color(0xFFA9844A), fontWeight: FontWeight.w900),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          i.name,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          '${i.code}${_byCategory ? ' · ${OfferPicker.groupOf(i.row)}' : ''} · score ${i.score} · max ${i.maxOff}% off',
                          style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        Fmt.money(i.sell),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textMuted,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                      Text(
                        Fmt.money(i.offerPrice),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF07533D)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _fact('Cost', Fmt.money(i.cost)),
                  _fact(
                    'Left',
                    '${Fmt.money(i.profitAfter)}${m == null ? '' : ' (${m.toStringAsFixed(1)}%)'}',
                    color: i.profitAfter < 0
                        ? AppTheme.danger
                        : (m ?? 0) < 10
                        ? const Color(0xFFC27C0E)
                        : AppTheme.success,
                  ),
                  _fact('Stock', '${Fmt.qty(i.stock)} · ${Fmt.money(i.stockCost, compact: true)}'),
                  _fact('Age', '${Fmt.toInt(i.row['avg_age'])} d'),
                  _fact('Last sale', lastSale.isEmpty ? 'never' : Fmt.day(lastSale)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fact(String label, String value, {Color? color}) => RichText(
    text: TextSpan(
      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: value,
          style: TextStyle(fontSize: 12, color: color ?? AppTheme.textPrimary, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}
