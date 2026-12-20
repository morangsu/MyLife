import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../domain/food_catalog.dart';
import '../domain/health_models.dart';

/// 健康模块仓储（Round 40）：本地食物库（内置 + 自定义）、饮食/运动记录、每日与 7 日汇总、目标设置。
/// 饮食日志保存营养快照，历史不随食物库修改而改变；删除走软删（可回收站恢复）。
class HealthRepository {
  final AppDatabase db;
  final Clock clock;
  final TagService tags;
  final AppSettingsService settings;

  HealthRepository(this.db, this.clock, this.tags, this.settings);

  /// 写入后异步向量化；由 AppServices 注入。
  void Function(String entityType, int entityId)? onEmbeddingNeeded;

  static const String weightKey = 'health.weight_kg';
  static const String targetKcalKey = 'health.target_kcal';
  static const String targetProteinKey = 'health.target_protein_g';
  static const String targetCarbsKey = 'health.target_carbs_g';
  static const String targetFatKey = 'health.target_fat_g';
  static const String heightKey = 'health.height_cm';

  // ---------- 目标设置 ----------

  Future<HealthTargets> loadTargets() async {
    double? parseD(String? s) => s == null ? null : double.tryParse(s);
    final weightRaw = parseD(await settings.get(weightKey));
    final weight = (weightRaw ?? 60).clamp(20.0, 400.0).toDouble();
    final target = (await settings.getInt(targetKcalKey) ?? 2000).clamp(800, 10000);
    final heightRaw = parseD(await settings.get(heightKey));
    final height = (heightRaw != null && heightRaw >= 100 && heightRaw <= 250) ? heightRaw : null;
    return HealthTargets(
      weightKg: weight,
      targetKcal: target,
      heightCm: height,
      targetProteinG: parseD(await settings.get(targetProteinKey)),
      targetCarbsG: parseD(await settings.get(targetCarbsKey)),
      targetFatG: parseD(await settings.get(targetFatKey)),
    );
  }

  Future<void> saveTargets(HealthTargets t) async {
    if (t.weightKg < 20 || t.weightKg > 400) throw ArgumentError('体重需在 20–400 kg 之间');
    if (t.targetKcal < 800 || t.targetKcal > 10000) throw ArgumentError('每日热量目标需在 800–10000 千卡之间');
    if (t.heightCm != null && (t.heightCm! < 100 || t.heightCm! > 250)) throw ArgumentError('身高需在 100–250 cm 之间');
    _nonNegative(t.targetProteinG, '蛋白质目标');
    _nonNegative(t.targetCarbsG, '碳水目标');
    _nonNegative(t.targetFatG, '脂肪目标');
    await settings.set(weightKey, t.weightKg.toString());
    await settings.set(targetKcalKey, '${t.targetKcal}');
    Future<void> putNullable(String key, double? v) async {
      if (v == null) {
        await settings.delete(key);
      } else {
        await settings.set(key, v.toString());
      }
    }
    await putNullable(heightKey, t.heightCm);
    await putNullable(targetProteinKey, t.targetProteinG);
    await putNullable(targetCarbsKey, t.targetCarbsG);
    await putNullable(targetFatKey, t.targetFatG);
  }

  // ---------- 食物库 ----------

  FoodOption _foodFromRow(Food r) => FoodOption(
        id: r.id,
        name: r.name,
        brand: r.brand,
        category: '自定义',
        kcalPer100g: r.kcalPer100g,
        proteinPer100g: r.proteinPer100g,
        carbsPer100g: r.carbsPer100g,
        fatPer100g: r.fatPer100g,
        servingLabel: r.servingLabel,
        servingGrams: r.servingGrams,
      );

  /// 内置 + 自定义（未删除）；[query] 按名称/品牌/分类模糊匹配。
  Future<List<FoodOption>> listFoods({String query = ''}) async {
    final customRows = await (db.select(db.foods)..where((f) => f.deletedAt.isNull())).get();
    final all = <FoodOption>[...builtinFoods, ...customRows.map(_foodFromRow)];
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where((f) => f.name.toLowerCase().contains(q) || (f.brand ?? '').toLowerCase().contains(q) || f.category.toLowerCase().contains(q))
        .toList();
  }

  /// 按名称查找（内置优先，再查自定义启用项），用于 AI 工具估算营养。
  Future<FoodOption?> findFoodByName(String name) async {
    final builtin = findBuiltinFoodByName(name);
    if (builtin != null) return builtin;
    final n = name.trim();
    if (n.isEmpty) return null;
    final row = await (db.select(db.foods)..where((f) => f.deletedAt.isNull() & f.name.equals(n))).getSingleOrNull();
    return row == null ? null : _foodFromRow(row);
  }

  Future<int> saveCustomFood({
    int? id,
    required String name,
    String? brand,
    double? kcalPer100g,
    double? proteinPer100g,
    double? carbsPer100g,
    double? fatPer100g,
    String? servingLabel,
    double? servingGrams,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('食物名称不能为空');
    _nonNegative(kcalPer100g, '热量');
    _nonNegative(proteinPer100g, '蛋白质');
    _nonNegative(carbsPer100g, '碳水');
    _nonNegative(fatPer100g, '脂肪');
    _positive(servingGrams, '参考份量');
    final nowMs = clock.now().millisecondsSinceEpoch;
    final b = _nonEmpty(brand);
    final sl = _nonEmpty(servingLabel);
    if (id == null) {
      return db.into(db.foods).insert(FoodsCompanion.insert(
            name: n,
            brand: Value(b),
            kcalPer100g: Value(kcalPer100g),
            proteinPer100g: Value(proteinPer100g),
            carbsPer100g: Value(carbsPer100g),
            fatPer100g: Value(fatPer100g),
            servingLabel: Value(sl),
            servingGrams: Value(servingGrams),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
    }
    final existing = await (db.select(db.foods)..where((f) => f.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError('食物不存在');
    await (db.update(db.foods)..where((f) => f.id.equals(id))).write(FoodsCompanion(
      name: Value(n),
      brand: Value(b),
      kcalPer100g: Value(kcalPer100g),
      proteinPer100g: Value(proteinPer100g),
      carbsPer100g: Value(carbsPer100g),
      fatPer100g: Value(fatPer100g),
      servingLabel: Value(sl),
      servingGrams: Value(servingGrams),
      updatedAt: Value(nowMs),
    ));
    return id;
  }

  Future<void> deleteCustomFood(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.foods)..where((f) => f.id.equals(id) & f.deletedAt.isNull())).write(FoodsCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
  }

  // ---------- 饮食记录 ----------

  Future<DietLog?> dietLogById(int id) =>
      (db.select(db.dietLogs)..where((d) => d.id.equals(id))).getSingleOrNull();

  Future<List<DietLog>> dietLogsForDate(String date) => (db.select(db.dietLogs)
        ..where((d) => d.localDate.equals(date) & d.deletedAt.isNull())
        ..orderBy([(d) => OrderingTerm.asc(d.id)]))
      .get();

  Future<int> createDietLog({
    required String localDate,
    required String mealType,
    int? foodId,
    required String foodName,
    double? amountGrams,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    String? note,
    List<String> tags = const [],
    String source = 'manual',
    bool aiGenerated = false,
  }) async {
    final date = _checkDate(localDate);
    final meal = _checkMeal(mealType);
    final name = foodName.trim();
    if (name.isEmpty) throw ArgumentError('食物名称不能为空');
    _nonNegative(amountGrams, '份量');
    _nonNegative(kcal, '热量');
    _nonNegative(proteinG, '蛋白质');
    _nonNegative(carbsG, '碳水');
    _nonNegative(fatG, '脂肪');
    final src = _checkSource(source);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final id = await db.transaction(() async {
      final id = await db.into(db.dietLogs).insert(DietLogsCompanion.insert(
            localDate: date,
            mealType: meal,
            foodId: Value(foodId),
            foodName: name,
            amountGrams: Value(amountGrams),
            kcal: Value(kcal),
            proteinG: Value(proteinG),
            carbsG: Value(carbsG),
            fatG: Value(fatG),
            note: Value(_nonEmpty(note)),
            tagsJson: Value(TagService.encode(tags)),
            source: Value(src),
            aiGenerated: Value(aiGenerated),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('diet', id));
    return id;
  }

  Future<void> updateDietLog(
    int id, {
    required String localDate,
    required String mealType,
    int? foodId,
    required String foodName,
    double? amountGrams,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    String? note,
    List<String> tags = const [],
  }) async {
    final date = _checkDate(localDate);
    final meal = _checkMeal(mealType);
    final name = foodName.trim();
    if (name.isEmpty) throw ArgumentError('食物名称不能为空');
    _nonNegative(amountGrams, '份量');
    _nonNegative(kcal, '热量');
    _nonNegative(proteinG, '蛋白质');
    _nonNegative(carbsG, '碳水');
    _nonNegative(fatG, '脂肪');
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      await (db.update(db.dietLogs)..where((d) => d.id.equals(id))).write(DietLogsCompanion(
        localDate: Value(date),
        mealType: Value(meal),
        foodId: Value(foodId),
        foodName: Value(name),
        amountGrams: Value(amountGrams),
        kcal: Value(kcal),
        proteinG: Value(proteinG),
        carbsG: Value(carbsG),
        fatG: Value(fatG),
        note: Value(_nonEmpty(note)),
        tagsJson: Value(TagService.encode(tags)),
        updatedAt: Value(nowMs),
      ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('diet', id));
  }

  Future<void> softDeleteDietLog(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.dietLogs)..where((d) => d.id.equals(id))).write(DietLogsCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
    scheduleMicrotask(() => onEmbeddingNeeded?.call('diet', id));
  }

  // ---------- 运动记录 ----------

  Future<ExerciseLog?> exerciseLogById(int id) =>
      (db.select(db.exerciseLogs)..where((e) => e.id.equals(id))).getSingleOrNull();

  Future<List<ExerciseLog>> exerciseLogsForDate(String date) => (db.select(db.exerciseLogs)
        ..where((e) => e.localDate.equals(date) & e.deletedAt.isNull())
        ..orderBy([(e) => OrderingTerm.asc(e.id)]))
      .get();

  Future<int> createExerciseLog({
    required String localDate,
    required String activityName,
    String? category,
    required int durationMin,
    double? met,
    double? caloriesBurned,
    double? distanceKm,
    String? note,
    List<String> tags = const [],
    String source = 'manual',
    bool aiGenerated = false,
  }) async {
    final date = _checkDate(localDate);
    final name = activityName.trim();
    if (name.isEmpty) throw ArgumentError('运动名称不能为空');
    if (durationMin <= 0) throw ArgumentError('运动时长需大于 0 分钟');
    _nonNegative(met, 'MET');
    _nonNegative(caloriesBurned, '消耗热量');
    _nonNegative(distanceKm, '距离');
    final src = _checkSource(source);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final id = await db.transaction(() async {
      final id = await db.into(db.exerciseLogs).insert(ExerciseLogsCompanion.insert(
            localDate: date,
            activityName: name,
            category: Value(_nonEmpty(category)),
            durationMin: durationMin,
            met: Value(met),
            caloriesBurned: Value(caloriesBurned),
            distanceKm: Value(distanceKm),
            note: Value(_nonEmpty(note)),
            tagsJson: Value(TagService.encode(tags)),
            source: Value(src),
            aiGenerated: Value(aiGenerated),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('exercise', id));
    return id;
  }

  Future<void> updateExerciseLog(
    int id, {
    required String localDate,
    required String activityName,
    String? category,
    required int durationMin,
    double? met,
    double? caloriesBurned,
    double? distanceKm,
    String? note,
    List<String> tags = const [],
  }) async {
    final date = _checkDate(localDate);
    final name = activityName.trim();
    if (name.isEmpty) throw ArgumentError('运动名称不能为空');
    if (durationMin <= 0) throw ArgumentError('运动时长需大于 0 分钟');
    _nonNegative(met, 'MET');
    _nonNegative(caloriesBurned, '消耗热量');
    _nonNegative(distanceKm, '距离');
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      await (db.update(db.exerciseLogs)..where((e) => e.id.equals(id))).write(ExerciseLogsCompanion(
        localDate: Value(date),
        activityName: Value(name),
        category: Value(_nonEmpty(category)),
        durationMin: Value(durationMin),
        met: Value(met),
        caloriesBurned: Value(caloriesBurned),
        distanceKm: Value(distanceKm),
        note: Value(_nonEmpty(note)),
        tagsJson: Value(TagService.encode(tags)),
        updatedAt: Value(nowMs),
      ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('exercise', id));
  }

  Future<void> softDeleteExerciseLog(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.exerciseLogs)..where((e) => e.id.equals(id))).write(ExerciseLogsCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
    scheduleMicrotask(() => onEmbeddingNeeded?.call('exercise', id));
  }

  // ---------- 汇总 ----------

  Future<DietDaySummary> dietSummary(String date) async {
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

  Future<ExerciseDaySummary> exerciseSummary(String date) async {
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
  Future<List<HealthDaySummary>> weeklySummaries(DateTime end, {int days = 7}) async {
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

  static String _checkDate(String raw) {
    final d = raw.trim();
    final parts = d.split('-');
    if (parts.length != 3 || parts[0].length != 4 || parts[1].length != 2 || parts[2].length != 2) {
      throw ArgumentError('日期格式需为 YYYY-MM-DD');
    }
    final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), day = int.tryParse(parts[2]);
    if (y == null || m == null || day == null) throw ArgumentError('日期格式需为 YYYY-MM-DD');
    final dt = DateTime(y, m, day);
    if (localDate(dt) != d) throw ArgumentError('日期格式需为 YYYY-MM-DD');
    return d;
  }

  static String _checkMeal(String raw) {
    if (!mealTypes.contains(raw)) throw ArgumentError('餐次不合法');
    return raw;
  }

  static String _checkSource(String raw) {
    const allowed = {'manual', 'ocr', 'ai', 'import'};
    if (!allowed.contains(raw)) throw ArgumentError('来源不合法');
    return raw;
  }

  static void _nonNegative(double? v, String label) {
    if (v != null && (v.isNaN || v.isInfinite || v < 0)) throw ArgumentError('$label 不能为负数');
  }

  static void _positive(double? v, String label) {
    if (v != null && (v.isNaN || v.isInfinite || v <= 0)) throw ArgumentError('$label 必须大于 0');
  }

  static String? _nonEmpty(String? raw) {
    final v = raw?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }
}