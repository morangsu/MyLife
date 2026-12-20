import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';

void main() {
  test('MonthDay.clamp 短月取月末', () {
    expect(MonthDay.clamp(2027, 2, 31), 28);
    expect(MonthDay.clamp(2028, 2, 31), 29);
    expect(MonthDay.clamp(2027, 4, 31), 30);
    expect(MonthDay.clamp(2027, 2, 30), 28);
    expect(MonthDay.clamp(2027, 12, 31), 31);
  });

  test('nextBilling 按月推进并 clamp', () {
    final next = nextBilling(DateTime(2027, 1, 31), 'monthly');
    expect(localDate(next), '2027-02-28');
    final next2 = nextBilling(DateTime(2027, 1, 31), 'quarterly');
    expect(localDate(next2), '2027-04-30');
    final next3 = nextBilling(DateTime(2026, 12, 15), 'monthly');
    expect(localDate(next3), '2027-01-15');
    final next4 = nextBilling(DateTime(2027, 1, 31), 'yearly');
    expect(localDate(next4), '2028-01-31');
    final weekly = nextBilling(DateTime(2027, 1, 31), 'weekly');
    expect(localDate(weekly), '2027-02-07');
  });

  test('localDate / monthKey', () {
    final d = DateTime(2026, 12, 18, 23, 59);
    expect(localDate(d), '2026-12-18');
    expect(monthKey(d), '2026-12');
  });

  test('monthDiff', () {
    expect(monthDiff(DateTime(2026, 12, 1), DateTime(2026, 12, 31)), 0);
    expect(monthDiff(DateTime(2026, 12, 1), DateTime(2027, 2, 1)), 2);
    expect(monthDiff(DateTime(2026, 12, 1), DateTime(2026, 11, 1)), -1);
  });
}
