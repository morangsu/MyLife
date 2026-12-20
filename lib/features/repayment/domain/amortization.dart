import '../../../core/clock/clock.dart';
import '../../../core/money/money.dart';

/// 回本进度（派生值，不落库）：金额全部由余数分配 S(k) 派生（§5.3）。
class RepaymentProgress {
  final int totalCents;
  final int periods;
  final int completedUnits;

  const RepaymentProgress({
    required this.totalCents,
    required this.periods,
    required this.completedUnits,
  });

  Allocation get _alloc => Allocation(totalCents: totalCents, periods: periods);

  int get cumulativeCents => _alloc.cumulative(completedUnits);
  int get remainingCents => _alloc.remaining(completedUnits);
  double get ratio => periods <= 0 ? 0 : (completedUnits / periods).clamp(0.0, 1.0);

  /// 每期计划金额（余数分配）。
  List<int> get schedule => _alloc.schedule;

  int installment(int i) => _alloc.installment(i);
}

/// 由回本项参数与已用次数/当前时间计算完成单元数（k）。
int repaymentCompletedUnits({
  required String mode,
  required int? expectedUses,
  required int? expectedMonths,
  required String startDate,
  required int usedCount,
  required DateTime now,
}) {
  if (mode == 'by_uses') {
    final n = expectedUses ?? 1;
    return usedCount > n ? n : usedCount;
  }
  final m = monthDiff(parseLocalDate(startDate), now);
  final max = expectedMonths ?? 1;
  if (m < 0) return 0;
  return m > max ? max : m;
}
