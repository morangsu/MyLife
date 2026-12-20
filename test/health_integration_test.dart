import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/health/data/health_repository.dart';
import 'package:my_life/features/recycle_bin/data/recycle_bin_repository.dart';
import 'package:my_life/features/semantic/data/semantic_index_service.dart';
import 'package:my_life/features/semantic/domain/embedder.dart';
import 'package:my_life/features/settings/data/backup_codec.dart';
import 'package:my_life/features/settings/data/backup_crypto.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/timeline/data/timeline_repository.dart';

class _ConstEmbedder implements Embedder {
  @override
  int get dimension => 4;
  @override
  String get modelVersion => 'const-4d';
  @override
  Future<List<double>> embed(String text) async => const [1.0, 0.0, 0.0, 0.0];
}

void main() {
  test('时间轴与语义索引：包含饮食/运动记录、分页与索引生命周期', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final tags = TagService(db);
    final health = HealthRepository(db, clock, tags, AppSettingsService(db, clock));
    final timeline = TimelineRepository(db, clock);
    final dietId = await health.createDietLog(localDate: '2026-12-19', mealType: 'lunch', foodName: '米饭（熟）', amountGrams: 150, kcal: 174, proteinG: 3.9, carbsG: 38.9, fatG: 0.5, tags: ['饮食']);
    final exId = await health.createExerciseLog(localDate: '2026-12-19', activityName: '跑步', category: '有氧', durationMin: 30, met: 8, caloriesBurned: 280, note: '夜跑');
    final oldDietId = await health.createDietLog(localDate: '2026-10-01', mealType: 'dinner', foodName: '牛肉面', kcal: 560);

    final page1 = await timeline.loadInitial();
    final dietEntry = page1.entries.firstWhere((e) => e.type == 'diet' && e.id == dietId);
    expect(dietEntry.title, '米饭（熟）');
    expect(dietEntry.subtitle, contains('午餐'));
    expect(dietEntry.subtitle, contains('150g'));
    expect(dietEntry.subtitle, contains('174 千卡'));
    expect(dietEntry.tags, ['饮食']);
    final exEntry = page1.entries.firstWhere((e) => e.type == 'exercise' && e.id == exId);
    expect(exEntry.title, '跑步');
    expect(exEntry.subtitle, contains('30 分钟'));
    expect(exEntry.subtitle, contains('280 千卡'));
    expect(page1.entries.any((e) => e.type == 'diet' && e.id == oldDietId), isFalse);
    expect(page1.hasMore, isTrue);
    final page2 = await timeline.loadOlder(beforeDate: page1.nextBeforeDate!);
    expect(page2.entries.any((e) => e.type == 'diet' && e.id == oldDietId), isTrue);
    expect(page2.entries.firstWhere((e) => e.type == 'diet' && e.id == oldDietId).subtitle, contains('晚餐'));

    final semantic = SemanticIndexService(db: db, clock: clock, embedder: _ConstEmbedder(), enableSqlVector: false);
    expect(await semantic.indexEntity('diet', dietId), 1);
    expect(await semantic.indexEntity('exercise', exId), 1);
    final hits = await semantic.search('午饭', minScore: 0.01);
    final keys = hits.map((h) => '${h.entityType}:${h.entityId}').toSet();
    expect(keys, containsAll(['diet:$dietId', 'exercise:$exId']));
    expect(await semantic.countIndexableEntities(), 3);
    expect(await semantic.reindexAll(), 3);
    await health.softDeleteDietLog(dietId);
    expect(await semantic.indexEntity('diet', dietId), 0);
    final after = await semantic.search('午饭', minScore: 0.01);
    expect(after.any((h) => h.entityType == 'diet' && h.entityId == dietId), isFalse);
    await db.close();
  });

  test('备份 v3：导出包含健康表、加密备份导入恢复并保留食物映射，重复合并去重', () async {
    final source = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final tags = TagService(source);
    final health = HealthRepository(source, clock, tags, AppSettingsService(source, clock));
    final foodId = await health.saveCustomFood(name: '自制便当', kcalPer100g: 150, proteinPer100g: 10, carbsPer100g: 15, fatPer100g: 6, servingLabel: '1份', servingGrams: 200);
    await health.createDietLog(localDate: '2026-12-19', mealType: 'lunch', foodId: foodId, foodName: '自制便当', amountGrams: 200, kcal: 300, proteinG: 20, carbsG: 30, fatG: 12, tags: ['自制']);
    await health.createExerciseLog(localDate: '2026-12-19', activityName: '跑步', category: '有氧', durationMin: 30, met: 8, caloriesBurned: 280, distanceKm: 5);
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final encrypted = await BackupService(source, clock).exportEncryptedBytesWithKey(key);
    final zipBytes = await BackupCrypto.decryptWithKey(encrypted, key);
    final payload = decodeBackupZipSync(zipBytes);
    expect(payload['schema_version'], 3);
    final tables = payload['tables'] as Map;
    expect((tables['foods'] as List).length, 1);
    expect((tables['diet_logs'] as List).length, 1);
    expect((tables['exercise_logs'] as List).length, 1);

    final dir = await Directory.systemTemp.createTemp('mylife_health_backup_');
    try {
      final file = File('${dir.path}${Platform.pathSeparator}health.backup');
      await file.writeAsBytes(encrypted);
      final target = AppDatabase.memory();
      final targetBackup = BackupService(target, clock);
      final report = await targetBackup.importBackup(file, key: key);
      expect(report, contains('恢复完成'));
      final foods = await target.select(target.foods).get();
      final diets = await target.select(target.dietLogs).get();
      final exercises = await target.select(target.exerciseLogs).get();
      expect(foods.single.name, '自制便当');
      expect(foods.single.kcalPer100g, 150);
      expect(diets.single.foodName, '自制便当');
      expect(diets.single.foodId, foods.single.id);
      expect(diets.single.kcal, 300);
      expect(exercises.single.activityName, '跑步');
      expect(exercises.single.caloriesBurned, 280);
      final mergeReport = await targetBackup.mergeBackup(file, key: key);
      expect(mergeReport, contains('合并完成'));
      expect((await target.select(target.foods).get()).length, 1);
      expect((await target.select(target.dietLogs).get()).length, 1);
      expect((await target.select(target.exerciseLogs).get()).length, 1);
      expect(mergeReport, contains('0 种食物'));
      await target.close();
    } finally {
      await dir.delete(recursive: true);
    }
    await source.close();
  });

  test('回收站：自定义食物/饮食/运动软删后可见、可恢复、可彻底删除', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final tags = TagService(db);
    final health = HealthRepository(db, clock, tags, AppSettingsService(db, clock));
    final foodId = await health.saveCustomFood(name: '自定义X', kcalPer100g: 100);
    final dietId = await health.createDietLog(localDate: '2026-12-19', mealType: 'lunch', foodId: foodId, foodName: '自定义X', amountGrams: 100, kcal: 100);
    final exId = await health.createExerciseLog(localDate: '2026-12-19', activityName: '跑步', durationMin: 20, met: 8, caloriesBurned: 186);
    await health.deleteCustomFood(foodId);
    await health.softDeleteDietLog(dietId);
    await health.softDeleteExerciseLog(exId);
    final rb = RecycleBinRepository(db, clock);
    final entries = await rb.listAll();
    expect(entries.map((e) => e.type).toSet(), containsAll(['food', 'diet', 'exercise']));
    await rb.restore('diet', dietId);
    expect((await health.dietLogById(dietId))!.deletedAt, isNull);
    await rb.restore('exercise', exId);
    expect((await health.exerciseLogById(exId))!.deletedAt, isNull);
    await rb.restore('food', foodId);
    expect((await health.listFoods(query: '自定义X')).length, 1);
    await rb.purge('diet', dietId);
    expect(await health.dietLogById(dietId), isNull);
    await rb.purge('exercise', exId);
    expect(await health.exerciseLogById(exId), isNull);
    await rb.purge('food', foodId);
    expect((await health.listFoods(query: '自定义X')), isEmpty);
    await db.close();
  });
}