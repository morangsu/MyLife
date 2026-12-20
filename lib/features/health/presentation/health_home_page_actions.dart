part of 'health_home_page.dart';

/// 健康首页：今日目标、饮食与运动汇总加载动作（从页面拆出）。
extension _HealthHomePageActions on _HealthHomePageState {
  Future<void> loadImpl() async {
    final s = _s!;
    final now = s.clock.now();
    final today = localDate(now);
    try {
      final results = await Future.wait<dynamic>([
        s.health.loadTargets(),
        s.health.dietSummary(today),
        s.health.exerciseSummary(today),
        s.health.weeklySummaries(now),
      ]);
      if (!mounted) return;
      applyState(() {
        _targets = results[0] as HealthTargets;
        _diet = results[1] as DietDaySummary;
        _exercise = results[2] as ExerciseDaySummary;
        _week = results[3] as List<HealthDaySummary>;
        _today = today;
        _loading = false;
      });
    } catch (_) {
      if (mounted) applyState(() => _loading = false);
    }
  }
}
