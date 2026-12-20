/// 金额值对象：全链路整数分，禁止 double 参与金额运算（技术设计 §5.10）。
class Money {
  final int cents;

  const Money._(this.cents);

  /// 单笔金额上限：1×10^12 分（100 亿元）。
  static const int maxCents = 1000000000000;

  static const Money zero = Money._(0);

  factory Money.cents(int cents) {
    if (cents < 0) {
      throw ArgumentError('金额不能为负');
    }
    if (cents > maxCents) {
      throw ArgumentError('金额超过上限');
    }
    return Money._(cents);
  }

  /// 解析用户输入："12.34" → 1234 分；最多 2 位小数；不接受负数、非法字符。
  static Money parse(String input) {
    final text = input.trim().replaceAll(',', '');
    if (text.isEmpty) {
      throw const FormatException('金额不能为空');
    }
    if (text.startsWith('-')) {
      throw const FormatException('金额不能为负');
    }
    final parts = text.split('.');
    if (parts.length > 2) {
      throw const FormatException('金额格式不正确');
    }
    final intPart = parts[0].isEmpty ? '0' : parts[0];
    final fracPart = parts.length == 2 ? parts[1] : '';
    if (fracPart.length > 2) {
      throw const FormatException('最多 2 位小数');
    }
    if (!RegExp(r'^\d+$').hasMatch(intPart) ||
        (fracPart.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fracPart))) {
      throw const FormatException('金额格式不正确');
    }
    final yuan = int.tryParse(intPart);
    if (yuan == null || yuan > maxCents ~/ 100) {
      throw const FormatException('金额超过上限');
    }
    final frac = fracPart.padRight(2, '0');
    final cents = yuan * 100 + (frac.isEmpty ? 0 : int.parse(frac));
    if (cents > maxCents) {
      throw const FormatException('金额超过上限');
    }
    return Money._(cents);
  }

  static Money? tryParse(String input) {
    try {
      return parse(input);
    } on FormatException {
      return null;
    }
  }

  Money operator +(Money other) => Money.cents(cents + other.cents);

  Money operator -(Money other) {
    if (cents < other.cents) {
      throw const FormatException('金额不足');
    }
    return Money.cents(cents - other.cents);
  }

  bool operator >(Money other) => cents > other.cents;
  bool operator >=(Money other) => cents >= other.cents;
  bool operator <(Money other) => cents < other.cents;

  /// 展示为元，固定 2 位小数：1234 → "12.34"。
  String format({bool symbol = false, bool thousands = false}) {
    final yuan = cents ~/ 100;
    final frac = (cents % 100).toString().padLeft(2, '0');
    var intStr = yuan.toString();
    if (thousands) {
      final buf = StringBuffer();
      for (var i = 0; i < intStr.length; i++) {
        if (i > 0 && (intStr.length - i) % 3 == 0) buf.write(',');
        buf.write(intStr[i]);
      }
      intStr = buf.toString();
    }
    return (symbol ? '¥' : '') + intStr + '.' + frac;
  }

  @override
  bool operator ==(Object other) => other is Money && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  String toString() => format();
}

/// 余数分配（技术设计 §5.3 / §5.10，P0-5 唯一金额口径）。
///
/// 总额 [totalCents] 均摊到 [periods] 期：
/// q = A ~/ N, r = A % N，第 i 期 p(i) = q + (i <= r ? 1 : 0)，
/// 前 k 期累计 S(k) = q*k + min(k, r)，恒有 S(N) = A。
class Allocation {
  final int totalCents;
  final int periods;

  const Allocation({required this.totalCents, required this.periods})
      : assert(periods > 0);

  int get q => totalCents ~/ periods;
  int get r => totalCents % periods;

  /// 第 [i] 期金额（1-based）。
  int installment(int i) {
    if (i < 1 || i > periods) {
      throw RangeError.range(i, 1, periods, 'i');
    }
    return q + (i <= r ? 1 : 0);
  }

  /// 前 [k] 期累计（k 会夹在 0..periods）。
  int cumulative(int k) {
    final kk = k < 0 ? 0 : (k > periods ? periods : k);
    return q * kk + (kk < r ? kk : r);
  }

  int remaining(int k) => totalCents - cumulative(k);

  /// 每期计划金额列表（用于展示每期计划表）。
  List<int> get schedule => [for (var i = 1; i <= periods; i++) installment(i)];
}
