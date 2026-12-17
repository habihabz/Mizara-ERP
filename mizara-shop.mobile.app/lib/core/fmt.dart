import 'package:intl/intl.dart';

typedef Json = Map<String, dynamic>;

/// Number / date helpers for API values (numbers can arrive as int, double or string).
class Fmt {
  static final NumberFormat _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  static final NumberFormat _inr2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  static double d(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0);
  static int i(dynamic v) => v == null ? 0 : (v is int ? v : (v is num ? v.toInt() : int.tryParse(v.toString()) ?? d(v).toInt()));
  static String s(dynamic v) => v == null ? '' : v.toString();

  /// ₹1,299 (paise shown only when there are any).
  static String money(dynamic v) {
    final x = d(v);
    return x == x.roundToDouble() ? _inr.format(x) : _inr2.format(x);
  }

  /// Discount % when MRP is above the price, else 0.
  static int off(dynamic price, dynamic mrp) {
    final p = d(price), m = d(mrp);
    return (m > p && p > 0) ? ((m - p) / m * 100).round() : 0;
  }

  static String date(dynamic v, [String pattern = 'dd MMM yyyy']) {
    final t = v is DateTime ? v : DateTime.tryParse(s(v));
    return t == null ? '' : DateFormat(pattern).format(t);
  }
}
