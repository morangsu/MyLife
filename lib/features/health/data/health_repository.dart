import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../domain/food_catalog.dart';
import '../domain/health_models.dart';
part 'health_repository_extras.dart';
part 'health_repository_logs.dart';
part 'health_repository_foods.dart';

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

  Future<HealthTargets> loadTargets() => HealthRepositoryFoods(this).loadTargetsImpl();
  Future<void> saveTargets(HealthTargets t) => HealthRepositoryFoods(this).saveTargetsImpl(t);
  Future<List<FoodOption>> listFoods({String query = ''}) => HealthRepositoryFoods(this).listFoodsImpl(query: query);
  Future<FoodOption?> findFoodByName(String name) => HealthRepositoryFoods(this).findFoodByNameImpl(name);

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

  Future<void> deleteCustomFood(int id) => HealthRepositoryFoods(this).deleteCustomFoodImpl(id);

  Future<DietLog?> dietLogById(int id) => HealthRepositoryLogs(this).dietLogByIdImpl(id);
  Future<List<DietLog>> dietLogsForDate(String date) => HealthRepositoryLogs(this).dietLogsForDateImpl(date);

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

  Future<void> softDeleteDietLog(int id) => HealthRepositoryLogs(this).softDeleteDietLogImpl(id);

  Future<ExerciseLog?> exerciseLogById(int id) => HealthRepositoryLogs(this).exerciseLogByIdImpl(id);
  Future<List<ExerciseLog>> exerciseLogsForDate(String date) => HealthRepositoryLogs(this).exerciseLogsForDateImpl(date);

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

  Future<void> softDeleteExerciseLog(int id) => HealthRepositoryLogs(this).softDeleteExerciseLogImpl(id);

  Future<DietDaySummary> dietSummary(String date) => HealthRepositorySummaries(this).dietSummaryImpl(date);
  Future<ExerciseDaySummary> exerciseSummary(String date) => HealthRepositorySummaries(this).exerciseSummaryImpl(date);
  Future<List<HealthDaySummary>> weeklySummaries(DateTime end, {int days = 7}) => HealthRepositorySummaries(this).weeklySummariesImpl(end, days: days);
}
