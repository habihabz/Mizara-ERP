import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/screens/sales/sales_mix_screen.dart';

void main() {
  final rows = [
    {
      'period': '2026-11',
      'category': 'JEWELLERY',
      'item_group': 'RING',
      'brand': 'GENERAL',
      'qty': 2,
      'sales': 100,
      'profit': 40,
    },
    {
      'period': '2026-12',
      'category': 'JEWELLERY',
      'item_group': 'RING',
      'brand': 'GENERAL',
      'qty': 1,
      'sales': 300,
      'profit': 60,
    },
    {
      'period': '2026-12',
      'category': 'JEWELLERY',
      'item_group': 'NECKLACE',
      'brand': 'DAZLLER',
      'qty': 1,
      'sales': 200,
      'profit': 100,
    },
    {
      'period': '2026-12',
      'category': 'COSMETICS',
      'item_group': 'RING',
      'brand': "POND'S",
      'qty': 4,
      'sales': 50,
      'profit': 5,
    },
  ];
  final prev = [
    {
      'period': '',
      'category': 'JEWELLERY',
      'item_group': 'RING',
      'brand': 'GENERAL',
      'qty': 1,
      'sales': 200,
      'profit': 50,
    },
  ];

  test('by category: totals, GP %, periods and the period before', () {
    final g = SalesMix.build(rows, prev);
    expect(g.map((x) => x.name), ['JEWELLERY', 'COSMETICS']);
    expect(g[0].sales, 600);
    expect(g[0].gp, closeTo(33.33, 0.01));
    expect(g[0].periodSales['2026-12'], 500);
    expect(g[0].periodGp('2026-11'), 40);
    expect(g[0].prevSales, 200);
    expect(g[0].growth, 200);
    expect(g[0].prevGp, 25);
    expect(g[1].prevGp, isNull);
  });

  test('by group keeps groups of different categories apart; brand filter', () {
    expect(SalesMix.build(rows, prev, by: 'item_group').length, 3);
    final b = SalesMix.build(rows, prev, by: 'brand', category: 'JEWELLERY');
    expect(b.map((x) => x.name), ['GENERAL', 'DAZLLER']);
    expect(SalesMix.build(rows, prev, brand: 'DAZLLER').single.sales, 200);
  });

  test('period keys and labels', () {
    expect(SalesMix.periods(rows), ['2026-11', '2026-12']);
    expect(SalesMix.periodLabel('2026-12', 'month'), 'Dec 2026');
    expect(SalesMix.periodLabel('2026-11-30', 'week'), 'w/c 30 Nov');
  });
}
