import 'package:erp_mobile_app/models/purchase_model.dart' show Lookup;
import 'package:erp_mobile_app/providers/staff_provider.dart';
import 'package:erp_mobile_app/screens/staff/advance_pay_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

Future<void> pump(WidgetTester t, AdvanceEntry a) async {
  await t.pumpWidget(MaterialApp(
      home: Scaffold(
          body: AdvancePayField(
              entry: a,
              shop: 1,
              banks: const [Lookup(7, 'Bank A')],
              onChanged: () {},
              post: (e, _) async => http.Response(
                  e.endsWith('getMoneyPots') ? '[{"mp_id":3,"mp_shop":1,"mp_type":"Cash","mp_name":"Cash box","mp_balance":9000}]' : '{"rows":[]}', 200)))));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('cash box by default; the notes are the amount', (t) async {
    final a = AdvanceEntry(employee: 1);
    await pump(t, a);
    expect(a.pot, 3);
    await t.tap(find.text('Enter the notes paid *'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, '2');
    await t.pumpAndSettle();
    await t.ensureVisible(find.textContaining('Use '));
    await t.tap(find.textContaining('Use '));
    await t.pumpAndSettle();
    final j = a.toJson(1);
    expect((j['sa_amount'], j['sa_pot'], j['sa_account']), (1000, 3, null));
    expect(j['sa_denoms'], '[{"t":"N","d":500,"c":2}]');
  });

  testWidgets('bank: no pot, no notes', (t) async {
    final a = AdvanceEntry(employee: 1);
    await pump(t, a);
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Bank: Bank A').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '750');
    final j = a.toJson(1);
    expect((j['sa_amount'], j['sa_pot'], j['sa_account'], j['sa_denoms']), (750, null, 7, null));
  });

  testWidgets('older entry without notes keeps its amount', (t) async {
    final a = AdvanceEntry(id: 5, employee: 1, amount: 300);
    await pump(t, a);
    expect((a.amount, a.pot, a.denoms), (300, 3, null));
  });
}
