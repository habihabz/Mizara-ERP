import 'package:intl/intl.dart';

/// Shared number / date helpers for API values (numbers may arrive as int, double or string).
class Fmt {
  static final NumberFormat _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 2);
  static final NumberFormat _money0 = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 0);
  static final DateFormat _day = DateFormat('dd MMM yyyy');
  static final DateFormat _api = DateFormat('yyyy-MM-dd');

  static double toDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static int toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? (double.tryParse(v.toString())?.toInt() ?? 0);
  }

  static String str(dynamic v) => v == null ? '' : v.toString();

  /// ₹ 1,23,456.00 — drops the paise for whole amounts when [compact].
  static String money(dynamic v, {bool compact = false}) {
    final d = toDouble(v);
    return (compact && d == d.roundToDouble()) ? _money0.format(d) : _money.format(d);
  }

  static final NumberFormat _qty = NumberFormat('#,##,##0.###', 'en_IN');

  /// Quantity without trailing zeros: 1,360 · 2.5 · 0.25
  static String qty(dynamic v) => _qty.format(toDouble(v));

  static DateTime? date(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }

  static String day(dynamic v) {
    final d = date(v);
    return d == null ? '' : _day.format(d);
  }

  /// yyyy-MM-dd for request bodies.
  static String apiDate(DateTime d) => _api.format(d);
}
