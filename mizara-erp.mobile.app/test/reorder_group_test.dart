import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/screens/reorder/supplier_reorder_screen.dart';

Map<String, dynamic> r(int sup, String name, String item, String status, {num? qty, num last = 4, num rate = 10, num saving = 0}) => {
      'supplier_id': sup, 'supplier': name, 'phone': null, 'item': item, 'code': 'C-$item', 'unit': 'PCS', 'status': status,
      'suggested_qty': qty, 'last_qty_here': last, 'rate': rate, 'saving_per_unit': saving,
    };

void main() {
  test('groups by supplier, most out-of-stock first, totals use suggested or last-bought qty', () {
    final g = ReorderGroup.build([
      r(1, 'A', 'x', 'Running out', qty: 5),
      r(2, 'B', 'y', 'Out of stock', qty: null, last: 3, rate: 20),
      r(2, 'B', 'z', 'Out of stock', qty: 2, rate: 20, saving: 1.5),
    ]);
    expect(g.map((e) => e.supplier), ['B', 'A']);
    expect(g.first.outOfStock, 2);
    expect(g.first.amount, 3 * 20 + 2 * 20);
    expect(g.first.saving, 3.0);
    expect(g.last.amount, 50);
    expect(g.first.orderText('pcs'), 'Order for B\n• y (C-y) — 3 PCS\n• z (C-z) — 2 PCS');
  });
}
