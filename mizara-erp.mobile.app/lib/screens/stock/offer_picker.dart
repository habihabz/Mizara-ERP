import '../../core/services/qbizo_api.dart';
import '../../core/utils/format.dart';

/// One stock item scored for this week's offer.
class OfferItem {
  final QbizoRow row;
  final String group;
  final double cost, sell, stock, stockCost, offerPrice;
  final int maxOff; // biggest offer in 5% steps that keeps the profit asked for
  final bool eligible;
  final bool bigger; // could take the bigger offer: kept for that week
  final double maxOffExact;
  final int score; // 0–100
  int pick = 0; // 1.. within its group, 0 = not picked

  OfferItem(
    this.row,
    this.group, {
    required this.cost,
    required this.sell,
    required this.stock,
    required this.stockCost,
    required this.offerPrice,
    required this.maxOff,
    required this.eligible,
    required this.bigger,
    required this.maxOffExact,
    required this.score,
  });

  double get profitAfter => offerPrice - cost;
  double? get marginAfter => offerPrice != 0 ? profitAfter * 100 / offerPrice : null;
  double get gp => sell != 0 ? (sell - cost) * 100 / sell : 0;
  double get offerStock => offerPrice * stock;
  double get profitStock => profitAfter * stock;
  String get name => Fmt.str(row['item']).trim();
  String get code => Fmt.str(row['code']);
}

/// Weekly offer picker over the Qbizo "ageing" rows. Same rules as the web page Offline ERP > Weekly Offer Picker:
/// offer price = selling × (1 − offer %); an item can take the offer when the offer price keeps at least [keepPct] %
/// profit (of the offer price) over the purchase price; score = age 35 + slow selling 25 + stock value in the group 20
/// + margin close to the offer 20; the best [perGroup] of each category ([byCategory], default) or item group are the
/// picks ([OfferItem.group] = that category or group).
class OfferPicker {
  static List<OfferItem> score(
    List<QbizoRow> rows, {
    required double offerPct,
    double keepPct = 5,
    int perGroup = 10,
    bool byCategory = true,
    int minAge = 30,
    String category = '',
    double upTo = 0,
  }) {
    final d = offerPct.clamp(1, 90) / 100;
    final up = upTo > offerPct ? upTo / 100 : 0.0; // items that can take this bigger offer are kept for it
    final k = keepPct.clamp(0, 50) / 100;
    final items = rows.where((r) {
      final cost = Fmt.toDouble(r['purchase_price']), sell = Fmt.toDouble(r['sell_price']);
      if (cost <= 0 || sell <= cost || Fmt.toDouble(r['stock']) <= 0) return false;
      if (Fmt.toDouble(r['avg_age']) < minAge) return false;
      return category.isEmpty || catOf(r) == category;
    }).toList();
    final maxCost = <String, double>{};
    for (final r in items) {
      final g = byCategory ? catOf(r) : groupOf(r), v = Fmt.toDouble(r['stock_cost']);
      if (v > (maxCost[g] ?? 0)) maxCost[g] = v;
    }
    final scored = [
      for (final r in items)
        _score(r, byCategory ? catOf(r) : groupOf(r), d, k, up, maxCost[byCategory ? catOf(r) : groupOf(r)] ?? 0),
    ];
    final byGroup = <String, List<OfferItem>>{};
    for (final i in scored.where((i) => i.eligible)) {
      byGroup.putIfAbsent(i.group, () => []).add(i);
    }
    for (final list in byGroup.values) {
      list.sort((a, b) => b.score.compareTo(a.score));
      for (var n = 0; n < list.length && n < perGroup; n++) {
        list[n].pick = n + 1;
      }
    }
    return scored;
  }

  static OfferItem _score(QbizoRow r, String key, double d, double k, double up, double groupMax) {
    final cost = Fmt.toDouble(r['purchase_price']), sell = Fmt.toDouble(r['sell_price']);
    final offer = (sell * (1 - d) * 100).round() / 100;
    final maxOff = (1 - cost / (sell * (1 - k))).clamp(0.0, 1.0);
    final age = (Fmt.toDouble(r['avg_age']) / 180).clamp(0.0, 1.0);
    final sold30 = Fmt.toDouble(r['sold30']);
    final slow = sold30 <= 0 ? 1.0 : (Fmt.toDouble(r['days_cover']) / 180).clamp(0.0, 1.0);
    final value = groupMax > 0 ? Fmt.toDouble(r['stock_cost']) / groupMax : 0.0;
    final fit = maxOff >= d ? 1 - ((maxOff - d) / 0.3).clamp(0.0, 1.0) : 0.0;
    return OfferItem(
      r,
      key,
      cost: cost,
      sell: sell,
      stock: Fmt.toDouble(r['stock']),
      stockCost: Fmt.toDouble(r['stock_cost']),
      offerPrice: offer,
      maxOff: (maxOff * 20).floor() * 5,
      eligible: maxOff >= d && (up == 0 || maxOff < up),
      bigger: up > 0 && maxOff >= up,
      maxOffExact: maxOff,
      score: (age * 35 + slow * 25 + value * 20 + fit * 20).round(),
    );
  }

  static String groupOf(QbizoRow r) => Fmt.str(r['item_group']).isEmpty ? 'Other' : Fmt.str(r['item_group']);
  static String catOf(QbizoRow r) => Fmt.str(r['category']).isEmpty ? 'Other' : Fmt.str(r['category']);

  /// The picks as plain text (by group), for WhatsApp or the shop team.
  static String listText(List<OfferItem> items, num offerPct) {
    final picks = items.where((i) => i.pick > 0).toList()
      ..sort((a, b) {
        final c = a.group.compareTo(b.group);
        return c != 0 ? c : a.pick.compareTo(b.pick);
      });
    final b = StringBuffer('Offer $offerPct% off — ${picks.length} items\n');
    var g = '';
    for (final i in picks) {
      if (i.group != g) {
        g = i.group;
        b.write('\n$g\n');
      }
      b.writeln(
        '• ${i.name} (${i.code}) ${Fmt.money(i.sell)} → ${Fmt.money(i.offerPrice)} · stock ${Fmt.qty(i.stock)}',
      );
    }
    return b.toString().trimRight();
  }
}
