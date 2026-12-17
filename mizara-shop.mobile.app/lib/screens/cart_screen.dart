import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/account_provider.dart';
import '../providers/cart_provider.dart';
import '../widgets/common.dart';
import 'account_screen.dart';
import 'checkout_screen.dart';
import 'product_screen.dart';
import 'shell.dart';

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  Future<void> _checkout(BuildContext context) async {
    final cart = context.read<CartProvider>();
    await cart.refresh();
    if (!context.mounted) return;
    if (cart.orderable.isEmpty) {
      toast(context, 'Remove the sold-out items to continue', error: true);
      return;
    }
    if (!context.read<AccountProvider>().signedIn) {
      final ok = await Navigator.push<bool>(
          context, MaterialPageRoute(builder: (_) => const SignInScreen(reason: 'Sign in to place your order')));
      if (ok != true || !context.mounted) return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Your cart')),
      body: cart.lines.isEmpty
          ? EmptyState(
              icon: Icons.shopping_bag_outlined,
              title: 'Your cart is empty',
              text: 'Find something you love.',
              action: FilledButton(onPressed: () => Shell.goTo(context, 0), child: const Text('Start shopping')),
            )
          : RefreshIndicator(
              color: Brand.green,
              onRefresh: cart.refresh,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  for (final l in cart.lines) _line(context, l),
                  const SizedBox(height: 8),
                  _summary(cart),
                ],
              ),
            ),
      bottomNavigationBar: cart.lines.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration:
                    const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Brand.line))),
                child: Row(children: [
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FittedBox(
                        child: Text(Fmt.money(cart.subtotal),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ),
                      Text('${cart.orderable.fold(0, (s, l) => s + l.qty)} items · delivery at checkout',
                          style: const TextStyle(fontSize: 11, color: Brand.muted)),
                    ]),
                  ),
                  FilledButton(
                    onPressed: cart.refreshing || cart.orderable.isEmpty ? null : () => _checkout(context),
                    child: cart.refreshing
                        ? const SizedBox(
                            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Checkout'),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _line(BuildContext context, CartLine l) {
    final cart = context.read<CartProvider>();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: l.problem != null ? Brand.red.withValues(alpha: 0.4) : Brand.line),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: () => openProduct(context, l.slug, variant: l.variant),
          child: SizedBox(
            width: 84,
            height: 84,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Opacity(opacity: l.problem != null ? 0.5 : 1, child: NetImage(l.image)),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
            if (l.variantName.isNotEmpty)
              Text(l.variantName, style: const TextStyle(fontSize: 12, color: Brand.muted)),
            const SizedBox(height: 4),
            PriceLine(price: l.price, mrp: l.mrp, size: 14),
            if (l.problem != null)
              Text(l.problem!, style: const TextStyle(color: Brand.red, fontSize: 12, fontWeight: FontWeight.w600)),
            if (l.note != null) Text(l.note!, style: TextStyle(color: Colors.orange.shade800, fontSize: 12)),
            const SizedBox(height: 6),
            Row(children: [
              if (l.problem == null)
                QtyStepper(qty: l.qty, max: l.max < 1 ? 10 : l.max, onChanged: (q) => cart.setQty(l.variant, q)),
              const Spacer(),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline_rounded, color: Brand.muted),
                onPressed: () => cart.remove(l.variant),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _summary(CartProvider cart) {
    final saved = cart.mrpTotal - cart.subtotal;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Brand.goldLight, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        _row('Items total (MRP)', Fmt.money(cart.mrpTotal)),
        if (saved > 0) _row('You save', '− ${Fmt.money(saved)}', color: Brand.ok),
        const Divider(),
        _row('Subtotal', Fmt.money(cart.subtotal), bold: true),
        const SizedBox(height: 4),
        const Text('Delivery and cash-on-delivery charges are shown at checkout.',
            style: TextStyle(fontSize: 11, color: Brand.muted)),
      ]),
    );
  }

  Widget _row(String l, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(l, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null))),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color)),
        ]),
      );
}
