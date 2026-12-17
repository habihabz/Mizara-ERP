import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/screens/items/supplier_compare.dart';

Map<String, dynamic> s(int id, String name, double rate, int rank, {bool latest = false}) => {
      'supplier_id': id, 'supplier': name, 'last_rate': rate, 'price_rank': rank, 'latest': latest ? 1 : 0,
    };

void main() {
  test('one supplier: nothing to compare', () {
    expect(SupplierAdvice.from([s(1, 'A', 10, 1, latest: true)]), isNull);
  });

  test('cheaper supplier than the latest one: saving shown', () {
    final a = SupplierAdvice.from([s(655, 'Ashapura', 250, 2, latest: true), s(503, 'A N Toys', 200, 1)])!;
    expect(a.best['supplier'], 'A N Toys');
    expect(a.latest!['supplier'], 'Ashapura');
    expect(a.savingPerUnit, 50);
    expect(a.savingPct, 20);
    expect(a.sameAsBest, isEmpty);
  });

  test('same lowest price: lists the others, no saving', () {
    final a = SupplierAdvice.from([
      s(523, 'Union', 34.5, 1, latest: true), s(502, 'Beauty Bazar', 34.5, 2), s(576, 'Rajadhani', 37.5, 3),
    ])!;
    expect(a.best['supplier'], 'Union');
    expect(a.sameAsBest, ['Beauty Bazar']);
    expect(a.savingPerUnit, 0);
  });
}
