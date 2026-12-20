import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/health/data/health_repository.dart';
import 'package:my_life/features/health/domain/exercise_catalog.dart';
import 'package:my_life/features/health/domain/food_catalog.dart';
import 'package:my_life/features/health/domain/health_models.dart';

void main() {
  test('健康仓储：本地食物库（内置+自定义）/ 饮食 CRUD / 汇总 / 7 日汇总 / 目标设置', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final tags = TagService(db);
    final settings = AppSettingsService(db, clock);
    final repo = HealthRepository(db, clock, tags, settings);

    final all = await repo.listFoods();
    expect(all.any((f) => f.builtin && f.name == '米饭（熟）'), isTrue);
    expect((await repo.listFoods(query: '米饭')).length, 1);
    final rice = findBuiltinFoodByName('米饭（熟）')!;
    expect(rice.kcalFor(150), closeTo(174, 0.01));

    final foodId = await repo.saveCustomFood(name: '自制鸡胸肉沙拉', brand: '自制', kcalPer100g: 120, proteinPer100g: 15, carbsPer100g: 8, fatPer100g: 4, servingLabel: '1份', servingGrams: 200);
    final custom = (await repo.listFoods(query: '沙拉')).single;
    expect(custom.id, foodId);
    expect(custom.builtin, isFalse);
    expect(custom.kcalFor(200), closeTo(240, 0.01));
    await repo.saveCustomFood(id: foodId, name: '自制鸡胸肉沙拉', brand: '自制', kcalPer100g: 130, proteinPer100g: 16, carbsPer100g: 8, fatPer100g: 4, servingLabel: '1份', servingGrams: 200);
    expect((await repo.listFoods(query: '沙拉')).single.kcalPer100g, 130);
    await expectLater(repo.saveCustomFood(name: '  '), throwsArgumentError);
    await expectLater(repo.saveCustomFood(name: 'x', kcalPer100g: -1), throwsArgumentError);

    final d1 = await repo.createDietLog(
      localDate: '2026-12-19', mealType: 'breakfast', foodId: null, foodName: '米饭（熟）',
      amountGrams: 150, kcal: 174, proteinG: 3.9, carbsG: 38.9, fatG: 0.5, tags: ['饮食'],
    );
    final d2 = await repo.createDietLog(
      localDate: '2026-12-19', mealType: 'lunch', foodName: '自制鸡胸肉沙拉', amountGrams: 200,
      kcal: 260, proteinG: 32, carbsG: 16, fatG: 8, note: '午饭',
    );
    await repo.createDietLog(localDate: '2026-12-18', mealType: 'dinner', foodName: '牛肉面', kcal: 560, proteinG: 30, carbsG: 70, fatG: 17.5);
    await repo.createDietLog(localDate: '2026-12-10', mealType: 'snack', foodName: '苹果', kcal: 104);
    await repo.softDeleteDietLog(d1);
    final logs = await repo.dietLogsForDate('2026-12-19');
    expect(logs.map((e) => e.id), [d2]);
    final sum = await repo.dietSummary('2026-12-19');
    expect(sum.entryCount, 1);
    expect(sum.kcal, 260);
    expect(sum.proteinG, 32);
    expect(TagService.decode((await repo.dietLogById(d2))!.tagsJson), isEmpty);
    await repo.updateDietLog(d2, localDate: '2026-12-19', mealType: 'dinner', foodName: '自制鸡胸肉沙拉', amountGrams: 150, kcal: 195, proteinG: 24, carbsG: 12, fatG: 6, note: '改到晚饭', tags: ['饮食']);
    final updated = (await repo.dietLogById(d2))!;
    expect(updated.mealType, 'dinner');
    expect(updated.kcal, 195);
    expect(TagService.decode(updated.tagsJson), ['饮食']);
    expect(await settings.get('health.target_kcal'), isNull);
    await expectLater(repo.createDietLog(localDate: '2026-12-19', mealType: 'brunch', foodName: 'x'), throwsArgumentError);
    await expectLater(repo.createDietLog(localDate: '2026-13-01', mealType: 'lunch', foodName: 'x'), throwsArgumentError);

    final exId = await repo.createExerciseLog(
      localDate: '2026-12-19', activityName: '跑步', category: '有氧', durationMin: 30, met: 8.0, caloriesBurned: 280, distanceKm: 5.0, tags: ['运动'],
    );
    await repo.createExerciseLog(localDate: '2026-12-18', activityName: '走路', durationMin: 45, met: 3.5, caloriesBurned: 157.5);
    await repo.createExerciseLog(localDate: '2026-12-10', activityName: '瑜伽/拉伸', durationMin: 20, met: 2.5, caloriesBurned: 50);
    final exSum = await repo.exerciseSummary('2026-12-19');
    expect(exSum.minutes, 30);
    expect(exSum.kcal, 280);
    expect(exSum.entryCount, 1);
    await repo.updateExerciseLog(exId, localDate: '2026-12-19', activityName: '跑步', category: '有氧', durationMin: 40, met: 8.0, caloriesBurned: 373.3, distanceKm: 6.5, note: '加量');
    expect((await repo.exerciseLogById(exId))!.durationMin, 40);
    await expectLater(repo.createExerciseLog(localDate: '2026-12-19', activityName: '跑步', durationMin: 0), throwsArgumentError);
    await repo.softDeleteExerciseLog((await repo.exerciseLogsForDate('2026-12-18')).single.id);

    final week = await repo.weeklySummaries(DateTime(2026, 12, 19));
    expect(week.length, 7);
    expect(week.first.date, '2026-12-13');
    expect(week.last.date, '2026-12-19');
    expect(week.last.diet.entryCount, 1);
    expect(week.last.diet.kcal, 195);
    expect(week.last.exercise.minutes, 40);
    expect(week.firstWhere((d) => d.date == '2026-12-18').diet.kcal, 560);
    expect(week.firstWhere((d) => d.date == '2026-12-18').exercise.entryCount, 0);

    await repo.saveTargets(const HealthTargets(weightKg: 70, targetKcal: 2100, targetProteinG: 100, targetCarbsG: 250, targetFatG: 60));
    final targets = await repo.loadTargets();
    expect(targets.weightKg, 70);
    expect(targets.targetKcal, 2100);
    expect(targets.targetProteinG, 100);
    await expectLater(repo.saveTargets(const HealthTargets(weightKg: 10)), throwsArgumentError);
    expect(estimateCaloriesBurned(met: 8, weightKg: 70, minutes: 30), closeTo(280, 0.001));

    await repo.deleteCustomFood(foodId);
    expect((await repo.listFoods(query: '沙拉')), isEmpty);
    await db.close();
  });
}