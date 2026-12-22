import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/screens/stock/offer_picker.dart';

Map<String, dynamic> row(
  String item,
  String group,
  double cost,
  double sell, {
  double stock = 10,
  int age = 100,
  double sold30 = 0,
  double? cover,
  String cat = 'JEWELLERY',
}) => {
  'item': item,
  'code': item,
  'item_group': group,
  'category': cat,
  'purchase_price': cost,
  'sell_price': sell,
  'stock': stock,
  'stock_cost': cost * stock,
  'avg_age': age,
  'sold30': sold30,
  'days_cover': cover,
};

void main() {
  test('30% off keeping 5%: needs about 35% margin; never below cost', () {
    final items = OfferPicker.score([
      row('A', 'RING', 60, 100), // 40% GP: can take 30% (offer 70, keeps 10 = 14.3%)
      row('B', 'RING', 68, 100), // 32% GP: 30% off leaves 2 (2.9%) < 5% → smaller offer only
      row('C', 'RING', 100, 100), // no margin: left out
    ], offerPct: 30);
    final a = items.firstWhere((i) => i.name == 'A'), b = items.firstWhere((i) => i.name == 'B');
    expect(items.length, 2);
    expect(a.eligible, isTrue);
    expect(a.offerPrice, 70);
    expect(a.profitAfter, 10);
    expect(a.maxOff, 35); // 1 - 60 / 95 = 36.8% → 35
    expect(b.eligible, isFalse);
    expect(b.maxOff, 25); // 1 - 68 / 95 = 28.4% → 25
    expect(b.pick, 0);
    expect(OfferPicker.score([row('B', 'RING', 68, 100)], offerPct: 30, keepPct: 0).single.eligible, isTrue);
  });

  test('picks per category by default', () {
    final items = OfferPicker.score(
      [
        row('Ring old', 'RING', 50, 100, age: 200),
        row('Necklace', 'NECKLACE', 50, 100, age: 120),
        row('Lipstick', 'LIPSTICK', 50, 100, age: 90, cat: 'COSMETICS'),
      ],
      offerPct: 30,
      perGroup: 1,
    );
    expect(items.where((i) => i.pick > 0).map((i) => '${i.group}:${i.name}').toList()..sort(), [
      'COSMETICS:Lipstick',
      'JEWELLERY:Ring old',
    ]);
  });

  test('30% leaves the items that can take 50% for the 50% week', () {
    final rows = [row('Fits 30', 'RING', 60, 100), row('Fits 50', 'RING', 40, 100)];
    final w30 = OfferPicker.score(rows, offerPct: 30, upTo: 50);
    expect(w30.where((i) => i.eligible).map((i) => i.name), ['Fits 30']);
    expect(w30.where((i) => i.bigger).map((i) => i.name), ['Fits 50']);
    final w50 = OfferPicker.score(rows, offerPct: 50);
    expect(w50.where((i) => i.eligible).map((i) => i.name), ['Fits 50']);
    expect(OfferPicker.score(rows, offerPct: 30).where((i) => i.eligible).length, 2); // no limit
  });

  test('picks per group: older, slower, bigger stock first; young stock left out', () {
    final items = OfferPicker.score(
      [
        row('Old slow', 'RING', 50, 100, age: 200),
        row('Fresh seller', 'RING', 50, 100, age: 40, sold30: 20, cover: 15),
        row('Mid', 'RING', 50, 100, age: 120, sold30: 2, cover: 150),
        row('Necklace', 'NECKLACE', 40, 100, age: 90),
        row('Too new', 'NECKLACE', 40, 100, age: 10),
      ],
      offerPct: 30,
      perGroup: 2,
      byCategory: false,
    );
    String pickOf(String n) => '${items.firstWhere((i) => i.name == n).pick}';
    expect(items.any((i) => i.name == 'Too new'), isFalse);
    expect([pickOf('Old slow'), pickOf('Mid'), pickOf('Fresh seller'), pickOf('Necklace')], ['1', '2', '0', '1']);
    final text = OfferPicker.listText(items, 30);
    expect(text, startsWith('Offer 30% off — 3 items'));
    expect(text.indexOf('NECKLACE') < text.indexOf('RING'), isTrue);
  });
}
