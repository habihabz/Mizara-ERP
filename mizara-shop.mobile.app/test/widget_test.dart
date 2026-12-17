import 'package:flutter_test/flutter_test.dart';
import 'package:mizara_shop_app/core/fmt.dart';
import 'package:mizara_shop_app/providers/cart_provider.dart';
import 'package:mizara_shop_app/screens/address_form_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('money and discount formatting', () {
    expect(Fmt.money(1299), '₹1,299');
    expect(Fmt.money('125000.5'), '₹1,25,000.50');
    expect(Fmt.off(750, 1000), 25);
    expect(Fmt.off(1000, 1000), 0);
    expect(Fmt.off(1000, null), 0);
  });

  test('cart merges the same variant and caps quantity', () async {
    SharedPreferences.setMockInitialValues({});
    final cart = CartProvider();
    await cart.init();
    cart.add(CartLine(variant: 7, slug: 'ring', name: 'Ring', price: 500, qty: 2, max: 3));
    cart.add(CartLine(variant: 7, slug: 'ring', name: 'Ring', price: 500, qty: 5));
    expect(cart.lines.length, 1);
    expect(cart.lines.first.qty, 3);
    expect(cart.subtotal, 1500);
    cart.remove(7);
    expect(cart.count, 0);
  });

  test('address one-liner skips empty parts', () {
    expect(
      addressText({'sca_line1': 'Flat 2', 'sca_line2': '', 'sca_city': 'Kochi', 'sca_state': 'Kerala', 'sca_pincode': '682001'}),
      'Flat 2, Kochi, Kerala 682001',
    );
  });
}
