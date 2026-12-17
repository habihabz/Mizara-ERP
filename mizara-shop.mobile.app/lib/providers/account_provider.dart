import 'package:flutter/foundation.dart';
import '../core/api.dart';
import '../core/fmt.dart';


/// Signed-in customer (same accounts as shop.mizarafancy.com), addresses and orders.
class AccountProvider extends ChangeNotifier {
  Json? customer;
  List<Json> addresses = [];
  bool ready = false;

  bool get signedIn => customer != null;
  String get firstName => Fmt.s(customer?['name']).split(' ').first;

  AccountProvider() {
    Api.onSignedOut = () {
      if (customer != null) {
        customer = null;
        addresses = [];
        notifyListeners();
      }
    };
  }

  Future<void> init() async {
    if (Api.hasSession) {
      try {
        final r = await Api.get('/api/Store/account/me');
        customer = r is Map && r['customer'] is Map ? Json.from(r['customer']) : null;
        if (customer == null) await Api.clearSession();
      } catch (_) {
        // offline: keep the session, try again later
      }
    }
    ready = true;
    notifyListeners();
  }

  Future<void> login(String login, String password) async {
    final r = Api.ok(await Api.post('/api/Store/account/login', {'login': login.trim(), 'password': password}));
    customer = Json.from(r['customer'] ?? {});
    notifyListeners();
  }

  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    String? username,
  }) async {
    final r = Api.ok(await Api.post('/api/Store/account/register', {
      'name': name.trim(),
      'username': (username ?? '').trim().isEmpty ? null : username!.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'password': password,
    }));
    if (r['customer'] is Map) {
      customer = Json.from(r['customer']);
    } else {
      final me = await Api.get('/api/Store/account/me');
      customer = me is Map && me['customer'] is Map ? Json.from(me['customer']) : null;
    }
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await Api.post('/api/Store/account/logout');
    } catch (_) {}
    await Api.clearSession();
    customer = null;
    addresses = [];
    notifyListeners();
  }

  Future<void> updateProfile({required String name, required String email, required String phone}) async {
    final r = Api.ok(await Api.post('/api/Store/account/updateProfile', {
      'name': name.trim(),
      'username': customer?['username'],
      'email': email.trim(),
      'phone': phone.trim(),
    }));
    if (r['customer'] is Map) customer = Json.from(r['customer']);
    notifyListeners();
  }

  Future<void> changePassword(String current, String password) async {
    Api.ok(await Api.post('/api/Store/account/changePassword', {'current': current, 'password': password}));
  }

  // ─── addresses ───
  Future<List<Json>> loadAddresses() async {
    final r = await Api.get('/api/Store/account/addresses');
    addresses = r is List ? r.map((e) => Json.from(e as Map)).toList() : [];
    notifyListeners();
    return addresses;
  }

  Json? get defaultAddress =>
      addresses.where((a) => Fmt.s(a['sca_default_yn']) == 'Y').firstOrNull ?? addresses.firstOrNull;

  Future<int> saveAddress(Json address) async {
    final r = Api.ok(await Api.post('/api/Store/account/saveAddress', address));
    await loadAddresses();
    return Fmt.i(r['id']);
  }

  Future<void> deleteAddress(int id) async {
    Api.ok(await Api.post('/api/Store/account/deleteAddress', {'id': id}));
    await loadAddresses();
  }

  // ─── orders ───
  Future<Json> checkoutConfig() async => Json.from(await Api.get('/api/Store/order/config') as Map);

  /// {ok, checkedWithCourier, serviceable, cod} — null if the PIN check itself failed.
  Future<Json?> serviceability(String pin) async {
    try {
      return Json.from(await Api.get('/api/Store/order/serviceability', {'pin': pin}) as Map);
    } catch (_) {
      return null;
    }
  }

  /// Places the order → {ok, no, pay?, payError?}.
  Future<Json> placeOrder({
    required int addressId,
    required String paymentMode,
    required List<Map<String, int>> items,
    String? notes,
  }) async =>
      Api.ok(await Api.post('/api/Store/order/place', {
        'address_id': addressId,
        'payment_mode': paymentMode,
        'notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
        'items': items,
      }));

  Future<Json> payAgain(String no) async => Api.ok(await Api.post('/api/Store/order/pay', {'no': no}));

  Future<bool> verifyPayment(String orderId, String paymentId, String signature) async {
    try {
      final r = await Api.post('/api/Store/order/verify', {
        'razorpay_order_id': orderId,
        'razorpay_payment_id': paymentId,
        'razorpay_signature': signature,
      });
      return r is Map && r['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Json>> orders() async {
    final r = await Api.get('/api/Store/order/list');
    return r is List ? r.map((e) => Json.from(e as Map)).toList() : [];
  }

  /// {order, items, events}
  Future<Json> order(String no) async => Json.from(await Api.get('/api/Store/order/detail', {'no': no}) as Map);

  Future<void> cancelOrder(String no, String reason) async {
    Api.ok(await Api.post('/api/Store/order/cancel', {'no': no, 'reason': reason}));
  }
}
