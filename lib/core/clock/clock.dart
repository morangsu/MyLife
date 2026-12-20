/// 时间抽象：所有时间相关逻辑走 Clock.now()，禁止直接 DateTime.now()（§5.6）。
abstract class Clock {
  DateTime now();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

class FakeClock implements Clock {
  DateTime current;
  FakeClock(this.current);

  @override
  DateTime now() => current;

  void advance(Duration d) => current = current.add(d);
  void set(DateTime t) => current = t;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 本地日历日 YYYY-MM-DD。
String localDate(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-${_two(dt.month)}-${_two(dt.day)}';

/// 月份键 YYYY-MM。
String monthKey(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-${_two(dt.month)}';

DateTime startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

DateTime startOfMonth(DateTime dt) => DateTime(dt.year, dt.month);

DateTime endOfMonth(DateTime dt) => DateTime(dt.year, dt.month + 1, 1)
    .subtract(const Duration(milliseconds: 1));

/// 每月第 N 日的短月 clamp 规则（RFC-003）：目标月无该日则取月末最后一日。
class MonthDay {
  static int clamp(int year, int month, int day) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    if (day < 1) return 1;
    return day > daysInMonth ? daysInMonth : day;
  }

  static DateTime date(int year, int month, int day) =>
      DateTime(year, month, clamp(year, month, day));
}

/// 周期推进（RFC-003）：按月/季/年推进时先算目标年月，再对目标月套 clamp；
/// weekly 固定加 7 天。基于上一个应还日推进，避免账期漂移。
DateTime nextBilling(DateTime anchor, String cycle) {
  switch (cycle) {
    case 'weekly':
      return anchor.add(const Duration(days: 7));
    case 'monthly':
      return _addMonthsClamped(anchor, 1);
    case 'quarterly':
      return _addMonthsClamped(anchor, 3);
    case 'yearly':
      return _addMonthsClamped(anchor, 12);
    default:
      throw ArgumentError('未知周期: $cycle');
  }
}

DateTime _addMonthsClamped(DateTime anchor, int months) {
  final total = anchor.year * 12 + (anchor.month - 1) + months;
  final year = total ~/ 12;
  final month = total % 12 + 1;
  return DateTime(year, month, MonthDay.clamp(year, month, anchor.day),
      anchor.hour, anchor.minute, anchor.second);
}

/// 本地日历月差（by_time 回本用）：只算年月差，忽略日。
int monthDiff(DateTime from, DateTime to) =>
    (to.year - from.year) * 12 + (to.month - from.month);

/// 解析 YYYY-MM-DD 为本地 DateTime。
DateTime parseLocalDate(String date) {
  final p = date.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}
