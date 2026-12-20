import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/money/money.dart';

void main() {
  group('Money.parse', () {
    test('0.1 → 10 分', () => expect(Money.parse('0.1').cents, 10));
    test('12.34 → 1234 分', () => expect(Money.parse('12.34').cents, 1234));
    test('12.3 → 1230 分（补足 2 位）', () => expect(Money.parse('12.3').cents, 1230));
    test('12.345 超精度拒绝', () => expect(() => Money.parse('12.345'), throwsFormatException));
    test('负数拒绝', () => expect(() => Money.parse('-1'), throwsFormatException));
    test('非法字符拒绝', () => expect(() => Money.parse('abc'), throwsFormatException));
    test('上限 1×10^12 分通过', () => expect(Money.parse('10000000000').cents, Money.maxCents));
    test('上限 +1 分拒绝', () => expect(() => Money.parse('10000000000.01'), throwsFormatException));
    test('千分位与空格', () => expect(Money.parse(' 1,234.50 ').cents, 123450));
  });

  group('Money 运算', () {
    test('0.01 累加 100 次 = 1.00', () {
      var m = Money.zero;
      for (var i = 0; i < 100; i++) {
        m = m + Money.cents(1);
      }
      expect(m.cents, 100);
      expect(m.format(), '1.00');
    });
    test('格式化', () {
      expect(Money.cents(1234).format(), '12.34');
      expect(Money.cents(1234).format(symbol: true), '¥12.34');
      expect(Money.cents(123456).format(thousands: true), '1,234.56');
    });
    test('减法不足拒绝', () => expect(() => Money.cents(1) - Money.cents(2), throwsFormatException));
    test('构造负数拒绝', () => expect(() => Money.cents(-1), throwsArgumentError));
    test('构造超上限拒绝', () => expect(() => Money.cents(Money.maxCents + 1), throwsArgumentError));
  });

  group('Allocation 余数分配', () {
    test('1 分 / 3 期：q=0,r=1，S(1)=1,S(2)=1,S(3)=1', () {
      const a = Allocation(totalCents: 1, periods: 3);
      expect(a.q, 0);
      expect(a.r, 1);
      expect(a.installment(1), 1);
      expect(a.installment(2), 0);
      expect(a.installment(3), 0);
      expect(a.cumulative(1), 1);
      expect(a.cumulative(2), 1);
      expect(a.cumulative(3), 1);
    });
    test('10000 分 / 3 期 合计等于总额', () {
      const a = Allocation(totalCents: 10000, periods: 3);
      expect(a.schedule.fold<int>(0, (s, e) => s + e), 10000);
      expect(a.cumulative(1), a.installment(1));
      expect(a.cumulative(2), a.installment(1) + a.installment(2));
      expect(a.cumulative(3), 10000);
      expect(a.remaining(2), 10000 - a.cumulative(2));
    });
    test('k 越界夹逼', () {
      const a = Allocation(totalCents: 100, periods: 4);
      expect(a.cumulative(-5), 0);
      expect(a.cumulative(99), 100);
      expect(a.remaining(99), 0);
    });
  });
}
