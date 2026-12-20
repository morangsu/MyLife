import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/money/money.dart';

void main() {
  test('Money.parse basic', () {
    expect(Money.parse('12.34').cents, 1234);
  });
}
