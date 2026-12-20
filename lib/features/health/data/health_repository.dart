import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../domain/food_catalog.dart';
import '../domain/health_models.dart';
import '../../../core/app_strings.dart';
part 'health_repository_extras.dart';
part 'health_repository_logs.dart';
part 'health_repository_foods.dart';
part 'health_repository_diet_writes.dart';
part 'health_repository_writes.dart';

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

  Future<int> saveCustomFood({int? id, required String name, String? brand, double? kcalPer100g, double? proteinPer100g, double? carbsPer100g, double? fatPer100g, String? servingLabel, double? servingGrams}) => HealthRepositoryWrites(this).saveCustomFoodImpl(id: id, name: name, brand: brand, kcalPer100g: kcalPer100g, proteinPer100g: proteinPer100g, carbsPer100g: carbsPer100g, fatPer100g: fatPer100g, servingLabel: servingLabel, servingGrams: servingGrams);

  Future<void> deleteCustomFood(int id) => HealthRepositoryFoods(this).deleteCustomFoodImpl(id);

  Future<DietLog?> dietLogById(int id) => HealthRepositoryLogs(this).dietLogByIdImpl(id);
  Future<List<DietLog>> dietLogsForDate(String date) => HealthRepositoryLogs(this).dietLogsForDateImpl(date);

  Future<int> createDietLog({required String localDate, required String mealType, int? foodId, required String foodName, double? amountGrams, double? kcal, double? proteinG, double? carbsG, double? fatG, String? note, List<String> tags = const [], String source = 'manual', bool aiGenerated = false}) => HealthRepositoryDietWrites(this).createDietLogImpl(localDate: localDate, mealType: mealType, foodId: foodId, foodName: foodName, amountGrams: amountGrams, kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG, note: note, tags: tags, source: source, aiGenerated: aiGenerated);
  Future<void> updateDietLog(int id, {required String localDate, required String mealType, int? foodId, required String foodName, double? amountGrams, double? kcal, double? proteinG, double? carbsG, double? fatG, String? note, List<String> tags = const []}) => HealthRepositoryDietWrites(this).updateDietLogImpl(id, localDate: localDate, mealType: mealType, foodId: foodId, foodName: foodName, amountGrams: amountGrams, kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG, note: note, tags: tags);

  Future<void> softDeleteDietLog(int id) => HealthRepositoryLogs(this).softDeleteDietLogImpl(id);

  Future<ExerciseLog?> exerciseLogById(int id) => HealthRepositoryLogs(this).exerciseLogByIdImpl(id);
  Future<List<ExerciseLog>> exerciseLogsForDate(String date) => HealthRepositoryLogs(this).exerciseLogsForDateImpl(date);

  Future<int> createExerciseLog({required String localDate, required String activityName, String? category, required int durationMin, double? met, double? caloriesBurned, double? distanceKm, String? note, List<String> tags = const [], String source = 'manual', bool aiGenerated = false}) => HealthRepositoryWrites(this).createExerciseLogImpl(localDate: localDate, activityName: activityName, category: category, durationMin: durationMin, met: met, caloriesBurned: caloriesBurned, distanceKm: distanceKm, note: note, tags: tags, source: source, aiGenerated: aiGenerated);
  Future<void> updateExerciseLog(int id, {required String localDate, required String activityName, String? category, required int durationMin, double? met, double? caloriesBurned, double? distanceKm, String? note, List<String> tags = const []}) => HealthRepositoryWrites(this).updateExerciseLogImpl(id, localDate: localDate, activityName: activityName, category: category, durationMin: durationMin, met: met, caloriesBurned: caloriesBurned, distanceKm: distanceKm, note: note, tags: tags);

  Future<void> softDeleteExerciseLog(int id) => HealthRepositoryLogs(this).softDeleteExerciseLogImpl(id);

  Future<DietDaySummary> dietSummary(String date) => HealthRepositorySummaries(this).dietSummaryImpl(date);
  Future<ExerciseDaySummary> exerciseSummary(String date) => HealthRepositorySummaries(this).exerciseSummaryImpl(date);
  Future<List<HealthDaySummary>> weeklySummaries(DateTime end, {int days = 7}) => HealthRepositorySummaries(this).weeklySummariesImpl(end, days: days);
}
