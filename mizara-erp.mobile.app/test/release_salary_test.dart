import 'package:erp_mobile_app/models/purchase_model.dart' show Lookup;
import 'package:erp_mobile_app/providers/staff_provider.dart';
import 'package:erp_mobile_app/screens/purchase/purchase_form_screen.dart' show notesLine, notesTotal;
import 'package:erp_mobile_app/screens/staff/release_salary_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test('money above the net is the extra', () {
    const notes = '[{"t":"N","d":500.00,"c":10}]';
    expect(notesTotal(notes), 5000);
    expect(notesLine(notes), '500 × 10');
    expect(salaryExtra(5000, 4550), 450);
    expect(salaryExtra(4513, 4512.35), 0.65);
    expect(salaryExtra(4500, 4550), -50);
  });

  test('salary row reads where it was paid from', () {
    final r = SalaryRow.fromJson({'ss_employee': 1, 'ss_shop': 2, 'ss_release_id': 3, 'ss_paid_mode': 'Cash', 'ss_paid_from': 'Savings box'});
    expect((r.shop, r.paidFrom, r.paidDenoms), (2, 'Savings box', ''));
  });

  testWidgets('extra asks incentive or bonus', (t) async {
    SalaryPayment? pay;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => Scaffold(
                body: TextButton(
                    onPressed: () async => pay = await showModalBottomSheet<SalaryPayment>(
                        context: c,
                        isScrollControlled: true,
                        builder: (_) => ReleaseSalarySheet(
                            row: const SalaryRow(employee: 1, name: 'Test', net: 4864.75, shop: 1), month: DateTime(2026, 12), banks: const [Lookup(7, 'Bank A')],
                            post: (e, _) async => http.Response(
                                e.endsWith('getMoneyPots') ? '[{"mp_id":3,"mp_shop":1,"mp_type":"Cash","mp_name":"Cash box","mp_balance":9000}]' : '{"rows":[]}', 200))),
                    child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // the cash box of the shop is chosen; 10 × 500 handed over for a net of 4,864.75
    await t.tap(find.text('Enter the notes paid *'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, '10');
    await t.pumpAndSettle();
    await t.ensureVisible(find.textContaining('Use '));
    await t.tap(find.textContaining('Use '));
    await t.pumpAndSettle();
    expect(find.text('500 × 10'), findsOneWidget);
    await t.ensureVisible(find.text('Release salary'));
    await t.tap(find.text('Release salary'));
    await t.pumpAndSettle();
    expect(find.textContaining('Add the extra to incentive or bonus?'), findsOneWidget);
    await t.tap(find.text('Bonus'));
    await t.pumpAndSettle();
    expect((pay?.extraType, pay?.amount, pay?.account, pay?.pot), ('Bonus', 5000, null, 3));
    expect(notesTotal(pay?.denoms), 5000);
  });

  testWidgets('staff member who owes the shop is released with nothing paid', (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: ReleaseSalarySheet(row: const SalaryRow(employee: 1, name: 'Test', net: -100), month: DateTime(2027, 1), banks: const []))));
    expect(find.textContaining('nothing to pay'), findsOneWidget);
    expect(find.text('Paid from (money book) *'), findsNothing);
    expect(t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton)).onPressed, isNotNull);
  });
}
