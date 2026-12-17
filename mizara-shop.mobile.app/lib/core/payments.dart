import 'dart:async';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'fmt.dart';

enum PayResult { paid, failed, cancelled }

class PayOutcome {
  final PayResult result;
  final String? orderId;
  final String? paymentId;
  final String? signature;
  final String? message;
  const PayOutcome(this.result, {this.orderId, this.paymentId, this.signature, this.message});
}

/// Opens Razorpay Checkout with the `pay` object the server returns from /order/place or /order/pay
/// ({key, order_id, amount, currency, name, description, order_no, prefill}). The server verifies the
/// signature afterwards (/order/verify) and the webhook confirms it too, so a paid order is never lost.
class Payments {
  static Future<PayOutcome> razorpay(Json pay) {
    final done = Completer<PayOutcome>();
    final rzp = Razorpay();

    void finish(PayOutcome o) {
      if (!done.isCompleted) done.complete(o);
      rzp.clear();
    }

    rzp.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
      finish(PayOutcome(PayResult.paid, orderId: r.orderId, paymentId: r.paymentId, signature: r.signature));
    });
    rzp.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      // code 2 = closed by the customer
      finish(PayOutcome(r.code == Razorpay.PAYMENT_CANCELLED ? PayResult.cancelled : PayResult.failed,
          message: r.message));
    });
    rzp.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse r) {
      finish(PayOutcome(PayResult.cancelled, message: 'Paid with ${r.walletName ?? 'wallet'} — we will confirm shortly'));
    });

    final prefill = pay['prefill'] is Map ? Map<String, dynamic>.from(pay['prefill']) : <String, dynamic>{};
    prefill.removeWhere((k, v) => v == null || v.toString().isEmpty);
    try {
      rzp.open({
        'key': pay['key'],
        'amount': pay['amount'],
        'currency': pay['currency'] ?? 'INR',
        'name': pay['name'],
        'description': pay['description'],
        'order_id': pay['order_id'],
        'prefill': prefill,
        'theme': {'color': '#07533D'},
      });
    } catch (e) {
      finish(PayOutcome(PayResult.failed, message: 'Could not open the payment window'));
    }
    return done.future;
  }
}
