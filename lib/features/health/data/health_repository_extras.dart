part of 'health_repository.dart';

/// 健康仓库：日/周汇总（从主文件拆出）。
extension HealthRepositorySummaries on HealthRepository {
  Future<DietDaySummary> dietSummaryImpl(String date) async {
    final rows = await dietLogsForDate(date);
    var kcal = 0.0, p = 0.0, c = 0.0, f = 0.0;
    for (final r in rows) {
      kcal += r.kcal ?? 0;
      p += r.proteinG ?? 0;
      c += r.carbsG ?? 0;
      f += r.fatG ?? 0;
    }
    return DietDaySummary(date: date, kcal: kcal, proteinG: p, carbsG: c, fatG: f, entryCount: rows.length);
  }

  Future<ExerciseDaySummary> exerciseSummaryImpl(String date) async {
    final rows = await exerciseLogsForDate(date);
    var minutes = 0;
    var kcal = 0.0;
    for (final r in rows) {
      minutes += r.durationMin;
      kcal += r.caloriesBurned ?? 0;
    }
    return ExerciseDaySummary(date: date, minutes: minutes, kcal: kcal, entryCount: rows.length);
  }

  /// 含 [end] 当天在内最近 [days] 天汇总（按日期升序返回）。
  Future<List<HealthDaySummary>> weeklySummariesImpl(DateTime end, {int days = 7}) async {
    final dates = <String>[
      for (var i = days - 1; i >= 0; i--) localDate(DateTime(end.year, end.month, end.day - i)),
    ];
    final start = dates.first;
    final endDate = dates.last;
    final dietRows = await (db.select(db.dietLogs)
          ..where((d) => d.deletedAt.isNull() & d.localDate.isBiggerOrEqualValue(start) & d.localDate.isSmallerOrEqualValue(endDate)))
        .get();
    final exRows = await (db.select(db.exerciseLogs)
          ..where((e) => e.deletedAt.isNull() & e.localDate.isBiggerOrEqualValue(start) & e.localDate.isSmallerOrEqualValue(endDate)))
        .get();
    final out = <HealthDaySummary>[];
    for (final date in dates) {
      var kcal = 0.0, p = 0.0, c = 0.0, f = 0.0, burned = 0.0;
      var dietCount = 0, exCount = 0, minutes = 0;
      for (final d in dietRows) {
        if (d.localDate != date) continue;
        dietCount++;
        kcal += d.kcal ?? 0;
        p += d.proteinG ?? 0;
        c += d.carbsG ?? 0;
        f += d.fatG ?? 0;
      }
      for (final e in exRows) {
        if (e.localDate != date) continue;
        exCount++;
        minutes += e.durationMin;
        burned += e.caloriesBurned ?? 0;
      }
      out.add(HealthDaySummary(
        date: date,
        diet: DietDaySummary(date: date, kcal: kcal, proteinG: p, carbsG: c, fatG: f, entryCount: dietCount),
        exercise: ExerciseDaySummary(date: date, minutes: minutes, kcal: burned, entryCount: exCount),
      ));
    }
    return out;
  }

  // ---------- 校验/工具 ----------
}

/// 健康仓库：参数校验辅助（从主类拆出）。
String _checkDate(String raw) {
  final d = raw.trim();
  final parts = d.split('-');
  if (parts.length != 3 || parts[0].length != 4 || parts[1].length != 2 || parts[2].length != 2) {
    throw ArgumentError(AppStrings.trData('日期格式需为 YYYY-MM-DD'));
  }
  final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), day = int.tryParse(parts[2]);
  if (y == null || m == null || day == null) throw ArgumentError(AppStrings.trData('日期格式需为 YYYY-MM-DD'));
  final dt = DateTime(y, m, day);
  if (localDate(dt) != d) throw ArgumentError(AppStrings.trData('日期格式需为 YYYY-MM-DD'));
  return d;
}

String _checkMeal(String raw) {
  if (!mealTypes.contains(raw)) throw ArgumentError(AppStrings.trData('餐次不合法'));
  return raw;
}

String _checkSource(String raw) {
  const allowed = {'manual', 'ocr', 'ai', 'import'};
  if (!allowed.contains(raw)) throw ArgumentError(AppStrings.trData('来源不合法'));
  return raw;
}

void _nonNegative(double? v, String label) {
  if (v != null && (v.isNaN || v.isInfinite || v < 0)) throw ArgumentError('${AppStrings.trData(label)}${AppStrings.trData(' 不能为负数')}');
}

void _positive(double? v, String label) {
  if (v != null && (v.isNaN || v.isInfinite || v <= 0)) throw ArgumentError('${AppStrings.trData(label)}${AppStrings.trData(' 必须大于 0')}');
}

String? _nonEmpty(String? raw) {
  final v = raw?.trim();
  return (v == null || v.isEmpty) ? null : v;
}
