import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/fmt.dart';
import '../core/payments.dart';
import '../core/theme.dart';
import '../providers/account_provider.dart';
import '../providers/cart_provider.dart';
import '../widgets/common.dart';
import 'address_form_screen.dart';
import 'orders_screen.dart';

/// Checkout: delivery address (with courier PIN check), payment (online via Razorpay / cash on delivery),
/// totals from the shop constants — same rules as shop.mizarafancy.com/checkout. The server re-checks everything.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  Json? _cfg;
  Json? _addr;
  Json? _pin; // {checkedWithCourier, serviceable, cod}
  bool _pinChecking = false;
  String? _mode; // Prepaid / COD
  final _notes = TextEditingController();
  bool _loading = true;
  bool _placing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final acc = context.read<AccountProvider>();
    try {
      final results = await Future.wait([acc.checkoutConfig(), acc.loadAddresses()]);
      _cfg = results[0] as Json;
      _addr = acc.defaultAddress;
      if (_addr != null) await _checkPin();
    } on SignedOutException {
      if (mounted) Navigator.pop(context);
      return;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _checkPin() async {
    final pin = Fmt.s(_addr?['sca_pincode']);
    if (pin.length != 6) return;
    setState(() => _pinChecking = true);
    _pin = await context.read<AccountProvider>().serviceability(pin);
    if (mounted) setState(() => _pinChecking = false);
  }

  // ─── totals (display only; the server computes the real ones) ───
  double get _sub => context.read<CartProvider>().subtotal;
  double get _shipFee {
    final free = Fmt.d(_cfg?['freeShippingAbove']);
    return free > 0 && _sub >= free ? 0 : Fmt.d(_cfg?['shippingFee']);
  }

  /// Why cash on delivery cannot be used, or null.
  String? get _codWhy {
    final cart = context.read<CartProvider>();
    if (_cfg?['cod'] != true) return 'Not available right now';
    if (!cart.allCod) return 'Not available for some items in your cart';
    final codMax = Fmt.d(_cfg?['codMax']);
    if (codMax > 0 && _sub + _shipFee + Fmt.d(_cfg?['codFee']) > codMax) return 'Available up to ${Fmt.money(codMax)}';
    if (_pin != null && _pin!['checkedWithCourier'] == true && _pin!['cod'] == false) return 'Not available at this PIN code';
    return null;
  }

  bool get _online => _cfg?['online'] == true;
  double get _codFee => _mode == 'COD' ? Fmt.d(_cfg?['codFee']) : 0;
  double get _total => _sub + _shipFee + _codFee;
  bool get _undeliverable => _pin != null && _pin!['checkedWithCourier'] == true && _pin!['serviceable'] == false;
  double get _minOrder => Fmt.d(_cfg?['minOrder']);

  String? get _blocker {
    if (_addr == null) return 'Add a delivery address';
    if (_undeliverable) return 'We cannot deliver to this PIN code yet';
    if (_mode == null) return 'Choose a payment method';
    if (_minOrder > 0 && _sub < _minOrder) return 'Minimum order is ${Fmt.money(_minOrder)}';
    return null;
  }

  void _pickDefaultMode() {
    if (_mode == 'COD' && _codWhy != null) _mode = null;
    if (_mode == 'Prepaid' && !_online) _mode = null;
    _mode ??= _online ? 'Prepaid' : (_codWhy == null ? 'COD' : null);
  }

  Future<void> _chooseAddress() async {
    final acc = context.read<AccountProvider>();
    final picked = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(shrinkWrap: true, children: [
            Padding(padding: const EdgeInsets.all(16), child: Text('Deliver to', style: Brand.serif(size: 22))),
            for (final a in acc.addresses)
              ListTile(
                leading: Icon(
                  Fmt.i(a['sca_id']) == Fmt.i(_addr?['sca_id']) ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: Brand.green,
                ),
                onTap: () => Navigator.pop(ctx, a),
                title: Text(Fmt.s(a['sca_name'])),
                subtitle: Text(addressText(a), style: const TextStyle(fontSize: 12)),
              ),
            ListTile(
              leading: const Icon(Icons.add_location_alt_outlined, color: Brand.green),
              title: const Text('Add a new address', style: TextStyle(color: Brand.green)),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || picked == null) return;
    if (picked == 'new') {
      final id = await Navigator.push<int>(context, MaterialPageRoute(builder: (_) => const AddressFormScreen()));
      if (!mounted || id == null) return;
      _addr = acc.addresses.where((a) => Fmt.i(a['sca_id']) == id).firstOrNull ?? acc.defaultAddress;
    } else {
      _addr = picked as Json;
    }
    setState(() => _pin = null);
    await _checkPin();
  }

  Future<void> _place() async {
    final problem = _blocker;
    if (problem != null) {
      toast(context, problem, error: true);
      return;
    }
    final acc = context.read<AccountProvider>();
    final cart = context.read<CartProvider>();
    setState(() => _placing = true);
    try {
      final r = await acc.placeOrder(
        addressId: Fmt.i(_addr!['sca_id']),
        paymentMode: _mode!,
        notes: _notes.text,
        items: cart.orderable.map((l) => {'variant': l.variant, 'qty': l.qty}).toList(),
      );
      final no = Fmt.s(r['no']);
      cart.clear();
      String? message;
      if (r['pay'] is Map) {
        final out = await Payments.razorpay(Json.from(r['pay'] as Map));
        if (out.result == PayResult.paid) {
          final ok = await acc.verifyPayment(out.orderId ?? '', out.paymentId ?? '', out.signature ?? '');
          message = ok ? 'Payment received — thank you!' : 'Payment received — we are confirming it.';
        } else {
          message = out.result == PayResult.cancelled
              ? 'Payment not completed. You can pay from the order page.'
              : 'Payment failed${out.message != null ? ': ${out.message}' : ''}. You can try again from the order page.';
        }
      } else if (r['payError'] != null) {
        message = 'Order saved, but the payment window could not open. You can pay from the order page.';
      } else {
        message = 'Order placed — pay when it arrives.';
      }
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderDetailScreen(no: no, banner: message)));
    } on SignedOutException {
      if (mounted) toast(context, 'Please sign in again', error: true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _placing = false);
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    if (!_loading && _cfg != null) _pickDefaultMode();

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      bottomNavigationBar: _loading || _cfg == null
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration:
                    const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Brand.line))),
                child: Row(children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Text(Fmt.money(_total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  FilledButton(
                    onPressed: _placing || _blocker != null ? null : _place,
                    child: _placing
                        ? const SizedBox(
                            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(_mode == 'Prepaid' ? 'Pay & place order' : 'Place order'),
                  ),
                ]),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Brand.green))
          : _cfg == null
              ? EmptyState(icon: Icons.wifi_off_rounded, title: 'Could not open checkout', text: _error)
              : ListView(padding: const EdgeInsets.all(12), children: [
                  _card('Delivery address', [
                    if (_addr == null)
                      FilledButton.icon(
                        onPressed: _chooseAddress,
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: const Text('Add delivery address'),
                      )
                    else ...[
                      Text(Fmt.s(_addr!['sca_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(addressText(_addr!), style: const TextStyle(fontSize: 13, color: Brand.muted)),
                      Text('Phone ${Fmt.s(_addr!['sca_phone'])}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
                      const SizedBox(height: 6),
                      if (_pinChecking)
                        const Text('Checking delivery…', style: TextStyle(fontSize: 12, color: Brand.muted))
                      else if (_pin?['checkedWithCourier'] == true)
                        Text(
                          _pin!['serviceable'] == true
                              ? 'Delivery available to ${Fmt.s(_addr!['sca_pincode'])}'
                              : 'Sorry, we cannot deliver to ${Fmt.s(_addr!['sca_pincode'])} yet',
                          style: TextStyle(
                              fontSize: 12, color: _pin!['serviceable'] == true ? Brand.ok : Brand.red, fontWeight: FontWeight.w600),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(onPressed: _chooseAddress, child: const Text('Change')),
                      ),
                    ],
                  ]),
                  _card('Payment', [
                    if (_online)
                      _payOption('Prepaid', 'Pay online', 'UPI, cards, net banking, wallets', null),
                    _payOption(
                      'COD',
                      'Cash on delivery',
                      Fmt.d(_cfg!['codFee']) > 0 ? '${Fmt.money(_cfg!['codFee'])} extra · pay when it arrives' : 'Pay when it arrives',
                      _codWhy,
                    ),
                    if (!_online && _codWhy != null)
                      const Text('No payment method is available for this order. Please contact us on WhatsApp.',
                          style: TextStyle(color: Brand.red, fontSize: 12)),
                  ]),
                  _card('Order summary', [
                    for (final l in cart.orderable)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          SizedBox(
                              width: 44,
                              height: 44,
                              child: ClipRRect(borderRadius: BorderRadius.circular(6), child: NetImage(l.image))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('${l.name}${l.variantName.isNotEmpty ? ' · ${l.variantName}' : ''} × ${l.qty}',
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                          ),
                          Text(Fmt.money(l.total), style: const TextStyle(fontSize: 13)),
                        ]),
                      ),
                    const Divider(),
                    _sumRow('Items', Fmt.money(_sub)),
                    _sumRow('Delivery', _shipFee == 0 ? 'Free' : Fmt.money(_shipFee)),
                    if (_codFee > 0) _sumRow('Cash on delivery fee', Fmt.money(_codFee)),
                    const Divider(),
                    _sumRow('Total', Fmt.money(_total), bold: true),
                    if (_shipFee > 0 && Fmt.d(_cfg!['freeShippingAbove']) > 0)
                      Text('Add ${Fmt.money(Fmt.d(_cfg!['freeShippingAbove']) - _sub)} more for free delivery.',
                          style: const TextStyle(fontSize: 12, color: Brand.ok)),
                    if (_minOrder > 0 && _sub < _minOrder)
                      Text('Minimum order is ${Fmt.money(_minOrder)}', style: const TextStyle(fontSize: 12, color: Brand.red)),
                  ]),
                  _card('Note for the shop (optional)', [
                    TextField(
                      controller: _notes,
                      maxLength: 300,
                      maxLines: 2,
                      decoration: const InputDecoration(hintText: 'e.g. gift wrap, call before delivery'),
                    ),
                  ]),
                ]),
    );
  }

  Widget _payOption(String mode, String title, String sub, String? disabledWhy) {
    final disabled = disabledWhy != null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: !disabled,
      leading: Icon(_mode == mode ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: disabled ? Brand.line : Brand.green),
      onTap: () => setState(() => _mode = mode),
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: disabled ? Brand.muted : Brand.ink)),
      subtitle: Text(disabledWhy ?? sub, style: TextStyle(fontSize: 12, color: disabled ? Brand.red : Brand.muted)),
    );
  }

  Widget _card(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: Brand.serif(size: 20)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _sumRow(String l, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(l, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null))),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        ]),
      );
}
