import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:erp_mobile_app/providers/sales_provider.dart';

void main() {
  DateTimeRange r(DateTime a, DateTime b) => DateTimeRange(start: a, end: b);
  final now = DateTime(2026, 3, 31, 15, 20);

  test('periods cover the right days', () {
    expect(SalesProvider.rangeFor(SalesPeriod.today, now, null), r(DateTime(2026, 3, 31), DateTime(2026, 3, 31)));
    expect(SalesProvider.rangeFor(SalesPeriod.yesterday, now, null), r(DateTime(2026, 3, 30), DateTime(2026, 3, 30)));
    expect(SalesProvider.rangeFor(SalesPeriod.last7, now, null), r(DateTime(2026, 3, 25), DateTime(2026, 3, 31)));
    expect(SalesProvider.rangeFor(SalesPeriod.thisMonth, now, null), r(DateTime(2026, 3, 1), DateTime(2026, 3, 31)));
    expect(SalesProvider.rangeFor(SalesPeriod.lastMonth, now, null), r(DateTime(2026, 2, 1), DateTime(2026, 2, 28)));
    expect(SalesProvider.rangeFor(SalesPeriod.lastMonth, DateTime(2026, 1, 10), null),
        r(DateTime(2025, 12, 1), DateTime(2025, 12, 31)));
  });

  test('comparison periods', () {
    // the day before
    expect(SalesProvider.previousFor(SalesPeriod.today, r(DateTime(2026, 3, 1), DateTime(2026, 3, 1))),
        r(DateTime(2026, 2, 28), DateTime(2026, 2, 28)));
    // previous 7 days
    expect(SalesProvider.previousFor(SalesPeriod.last7, r(DateTime(2026, 3, 25), DateTime(2026, 3, 31))),
        r(DateTime(2026, 3, 18), DateTime(2026, 3, 24)));
    // this month to the 31st → February, capped at its last day
    expect(SalesProvider.previousFor(SalesPeriod.thisMonth, r(DateTime(2026, 3, 1), DateTime(2026, 3, 31))),
        r(DateTime(2026, 2, 1), DateTime(2026, 2, 28)));
    // this month to the 17th → 1st–17th of last month
    expect(SalesProvider.previousFor(SalesPeriod.thisMonth, r(DateTime(2026, 12, 1), DateTime(2026, 12, 17))),
        r(DateTime(2026, 11, 1), DateTime(2026, 11, 17)));
    // last month (February) → all of January
    expect(SalesProvider.previousFor(SalesPeriod.lastMonth, r(DateTime(2026, 2, 1), DateTime(2026, 2, 28))),
        r(DateTime(2026, 1, 1), DateTime(2026, 1, 31)));
    // January → December of the year before
    expect(SalesProvider.previousFor(SalesPeriod.lastMonth, r(DateTime(2026, 1, 1), DateTime(2026, 1, 31))),
        r(DateTime(2025, 12, 1), DateTime(2025, 12, 31)));
  });
}
