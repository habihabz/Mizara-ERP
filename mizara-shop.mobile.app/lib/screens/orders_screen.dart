import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/fmt.dart';
import '../core/payments.dart';
import '../core/theme.dart';
import '../providers/account_provider.dart';
import '../widgets/common.dart';

const _steps = ['Placed', 'Confirmed', 'Ready to Ship', 'Shipped', 'Out for Delivery', 'Delivered'];

Color statusColor(String s) => switch (s) {
      'Delivered' => Brand.ok,
      'Cancelled' || 'RTO' || 'Returned' => Brand.red,
      'Pending Payment' => Colors.orange.shade800,
      _ => Brand.green,
    };

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<Json>? _orders;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final o = await context.read<AccountProvider>().orders();
      if (mounted) setState(() => _orders = o);
    } on SignedOutException {
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My orders')),
      body: _orders == null
          ? (_error != null
              ? EmptyState(icon: Icons.wifi_off_rounded, title: 'Could not load orders', text: _error)
              : const Center(child: CircularProgressIndicator(color: Brand.green)))
          : _orders!.isEmpty
              ? const EmptyState(icon: Icons.receipt_long_outlined, title: 'No orders yet', text: 'Your orders will show here.')
              : RefreshIndicator(
                  color: Brand.green,
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: _orders!.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final o = _orders![i];
                      final status = Fmt.s(o['so_status']);
                      final more = Fmt.i(o['line_count']) - 1;
                      return Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            await Navigator.push(context,
                                MaterialPageRoute(builder: (_) => OrderDetailScreen(no: Fmt.s(o['so_no']))));
                            _load();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: [
                              SizedBox(
                                width: 64,
                                height: 64,
                                child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8), child: NetImage(Fmt.s(o['first_image']))),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(
                                    '${Fmt.s(o['first_item'])}${more > 0 ? ' + $more more' : ''}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w500),
                                  ),
                                  const SizedBox(height: 2),
                                  Text('${Fmt.s(o['so_no'])} · ${Fmt.date(o['so_date'])}',
                                      style: const TextStyle(fontSize: 12, color: Brand.muted)),
                                  const SizedBox(height: 4),
                                  Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                                    Text(status,
                                        style: TextStyle(
                                            color: statusColor(status), fontWeight: FontWeight.w600, fontSize: 13)),
                                    Text(Fmt.money(o['so_total']), style: const TextStyle(fontWeight: FontWeight.w600)),
                                  ]),
                                ]),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: Brand.muted),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}

/// One order: status stepper, courier box, items, totals, address, timeline; Pay now / Cancel when allowed.
class OrderDetailScreen extends StatefulWidget {
  final String no;
  final String? banner;
  const OrderDetailScreen({super.key, required this.no, this.banner});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  Json? _d;
  String? _error;
  bool _busy = false;
  late String? _banner = widget.banner;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<AccountProvider>().order(widget.no);
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _pay() async {
    final acc = context.read<AccountProvider>();
    setState(() => _busy = true);
    try {
      final r = await acc.payAgain(widget.no);
      if (r['pay'] is Map) {
        final out = await Payments.razorpay(Json.from(r['pay'] as Map));
        if (out.result == PayResult.paid) {
          final ok = await acc.verifyPayment(out.orderId ?? '', out.paymentId ?? '', out.signature ?? '');
          _banner = ok ? 'Payment received — thank you!' : 'Payment received — we are confirming it.';
        } else if (out.result == PayResult.failed) {
          _banner = 'Payment failed${out.message != null ? ': ${out.message}' : ''}. Please try again.';
        }
      } else if (r['message'] != null) {
        _banner = Fmt.s(r['message']);
      }
      await _load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel() async {
    final reason = TextEditingController();
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: TextField(
          controller: reason,
          maxLength: 300,
          decoration: const InputDecoration(labelText: 'Reason (optional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep order')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel order', style: TextStyle(color: Brand.red))),
        ],
      ),
    );
    final text = reason.text;
    reason.dispose();
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AccountProvider>().cancelOrder(widget.no, text);
      _banner = 'Order cancelled.';
      await _load();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_d == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.no)),
        body: _error != null
            ? EmptyState(icon: Icons.receipt_long_outlined, title: 'Could not load this order', text: _error)
            : const Center(child: CircularProgressIndicator(color: Brand.green)),
      );
    }
    final o = Json.from(_d!['order'] as Map);
    final items = (_d!['items'] as List? ?? []).map((e) => Json.from(e as Map)).toList();
    final events = (_d!['events'] as List? ?? []).map((e) => Json.from(e as Map)).toList();
    final status = Fmt.s(o['so_status']);
    final canPay = Fmt.s(o['can_pay']) == 'Y';
    final canCancel = Fmt.s(o['can_cancel']) == 'Y';

    return Scaffold(
      appBar: AppBar(title: Text(Fmt.s(o['so_no']))),
      bottomNavigationBar: !(canPay || canCancel)
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [
                  if (canCancel)
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: Brand.red, side: const BorderSide(color: Brand.red)),
                        onPressed: _busy ? null : _cancel,
                        child: const Text('Cancel order'),
                      ),
                    ),
                  if (canCancel && canPay) const SizedBox(width: 10),
                  if (canPay)
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _pay,
                        child: Text('Pay ${Fmt.money(o['so_total'])}'),
                      ),
                    ),
                ]),
              ),
            ),
      body: RefreshIndicator(
        color: Brand.green,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (_banner != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Brand.greenLight, borderRadius: BorderRadius.circular(10)),
              child: Text(_banner!, style: const TextStyle(color: Brand.green, fontWeight: FontWeight.w600)),
            ),
          _card([
            Row(children: [
              Expanded(child: Text(status, style: Brand.serif(size: 26, color: statusColor(status)))),
              Text(Fmt.date(o['so_date']), style: const TextStyle(color: Brand.muted, fontSize: 12)),
            ]),
            Text(
              '${Fmt.s(o['so_payment_mode']) == 'COD' ? 'Cash on delivery' : 'Paid online'} · ${Fmt.s(o['so_payment_status'])}',
              style: const TextStyle(fontSize: 12, color: Brand.muted),
            ),
            if (Fmt.s(o['so_cancel_reason']).isNotEmpty)
              Text('Reason: ${Fmt.s(o['so_cancel_reason'])}', style: const TextStyle(fontSize: 12, color: Brand.red)),
            const SizedBox(height: 12),
            if (_steps.contains(status)) _stepper(status),
          ]),
          if (Fmt.s(o['so_awb']).isNotEmpty)
            _card([
              Text('Delivery', style: Brand.serif(size: 20)),
              const SizedBox(height: 6),
              _kv('Courier', Fmt.s(o['so_courier']).isEmpty ? 'Delhivery' : Fmt.s(o['so_courier'])),
              _kv('Tracking no.', Fmt.s(o['so_awb'])),
              if (Fmt.s(o['so_courier_status']).isNotEmpty)
                _kv('Latest', [Fmt.s(o['so_courier_status']), Fmt.s(o['so_courier_location'])].where((x) => x.isNotEmpty).join(' · ')),
              if (Fmt.s(o['so_expected_date']).isNotEmpty) _kv('Expected', Fmt.date(o['so_expected_date'])),
              if (Fmt.s(o['so_delivered_date']).isNotEmpty) _kv('Delivered', Fmt.date(o['so_delivered_date'])),
            ]),
          _card([
            Text('Items', style: Brand.serif(size: 20)),
            const SizedBox(height: 6),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: InkWell(
                  onTap: Fmt.s(it['soi_slug']).isEmpty
                      ? null
                      : () => openProduct(context, Fmt.s(it['soi_slug']), variant: Fmt.i(it['soi_variant'])),
                  child: Row(children: [
                    SizedBox(
                        width: 54,
                        height: 54,
                        child: ClipRRect(borderRadius: BorderRadius.circular(6), child: NetImage(Fmt.s(it['soi_image'])))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(Fmt.s(it['soi_name']), maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text(
                          '${Fmt.s(it['soi_variant_name']).isNotEmpty ? '${Fmt.s(it['soi_variant_name'])} · ' : ''}'
                          '${Fmt.money(it['soi_price'])} × ${Fmt.i(it['soi_qty'])}',
                          style: const TextStyle(fontSize: 12, color: Brand.muted),
                        ),
                      ]),
                    ),
                    Text(Fmt.money(it['soi_total']), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            const Divider(),
            _kv('Items', Fmt.money(o['so_items_total'])),
            _kv('Delivery', Fmt.d(o['so_shipping_fee']) == 0 ? 'Free' : Fmt.money(o['so_shipping_fee'])),
            if (Fmt.d(o['so_cod_fee']) > 0) _kv('Cash on delivery fee', Fmt.money(o['so_cod_fee'])),
            _kv('Total', Fmt.money(o['so_total']), bold: true),
          ]),
          _card([
            Text('Delivering to', style: Brand.serif(size: 20)),
            const SizedBox(height: 6),
            Text(Fmt.s(o['so_ship_name']), style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              [
                o['so_ship_line1'], o['so_ship_line2'], o['so_ship_landmark'], o['so_ship_city'],
                '${Fmt.s(o['so_ship_state'])} ${Fmt.s(o['so_ship_pincode'])}',
              ].map(Fmt.s).where((x) => x.trim().isNotEmpty).join(', '),
              style: const TextStyle(fontSize: 13, color: Brand.muted),
            ),
            Text('Phone ${Fmt.s(o['so_ship_phone'])}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
          ]),
          if (events.isNotEmpty)
            _card([
              Text('Updates', style: Brand.serif(size: 20)),
              const SizedBox(height: 6),
              for (final e in events.reversed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Icon(Icons.circle, size: 10, color: Brand.gold),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(Fmt.s(e['soe_title']), style: const TextStyle(fontWeight: FontWeight.w500)),
                        if (Fmt.s(e['soe_note']).isNotEmpty)
                          Text(Fmt.s(e['soe_note']), style: const TextStyle(fontSize: 12, color: Brand.muted)),
                        Text(Fmt.date(e['soe_date'], 'dd MMM yyyy, hh:mm a'),
                            style: const TextStyle(fontSize: 11, color: Brand.muted)),
                      ]),
                    ),
                  ]),
                ),
            ]),
        ]),
      ),
    );
  }

  Widget _stepper(String status) {
    final at = _steps.indexOf(status);
    return Row(
      children: List.generate(_steps.length, (i) {
        final done = i <= at;
        return Expanded(
          child: Column(children: [
            Row(children: [
              Expanded(child: Container(height: 2, color: i == 0 ? Colors.transparent : (done ? Brand.green : Brand.line))),
              Icon(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                  size: 18, color: done ? Brand.green : Brand.line),
              Expanded(
                  child: Container(
                      height: 2,
                      color: i == _steps.length - 1 ? Colors.transparent : (i < at ? Brand.green : Brand.line))),
            ]),
            const SizedBox(height: 4),
            Text(_steps[i],
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(fontSize: 9, color: done ? Brand.ink : Brand.muted)),
          ]),
        );
      }),
    );
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _kv(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(k, style: TextStyle(color: Brand.muted, fontWeight: bold ? FontWeight.w700 : null))),
          Expanded(
            child: Text(v,
                textAlign: TextAlign.right, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
          ),
        ]),
      );
}
