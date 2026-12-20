import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_audit_service.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/data/tools_registry.dart';
import 'package:my_life/features/health/data/health_repository.dart';
import 'package:my_life/features/health/domain/health_models.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late TodoRepository todo;
  late JournalRepository journal;
  late HealthRepository health;
  late AiToolExecutor executor;
  late AiAuditService audit;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 19, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    todo = TodoRepository(db, clock, tags);
    journal = JournalRepository(db, clock, tags);
    health = HealthRepository(db, clock, tags, AppSettingsService(db, clock));
    executor = AiToolExecutor(db: db, clock: clock, tags: tags, ledger: ledger, todo: todo, journal: journal);
    audit = AiAuditService(db: db, clock: clock, ledger: ledger, todo: todo, journal: journal);
  });

  tearDown(() async => db.close());

  test('AI createDietEntry：内置食物按份量估算、剥离禁止字段、写审计并同步标签', () async {
    final res = await executor.execute('createDietEntry', {
      'local_date': '2026-12-19',
      'meal_type': 'lunch',
      'food_name': '米饭（熟）',
      'amount_grams': 150,
      'tags_json': ['饮食', '工作日'],
      'note': '午饭',
      'id': 999,
      'source': 'manual',
      'deleted_at': 1,
    });
    expect(res.entityType, 'diet');
    expect(res.strippedFields, containsAll(['id', 'source', 'deleted_at']));
    final log = (await health.dietLogById(res.entityId))!;
    expect(log.mealType, 'lunch');
    expect(log.foodName, '米饭（熟）');
    expect(log.amountGrams, 150);
    expect(log.kcal, closeTo(174.0, 0.01));
    expect(log.proteinG, closeTo(3.9, 0.01));
    expect(log.carbsG, closeTo(38.85, 0.01));
    expect(log.fatG, closeTo(0.45, 0.01));
    expect(log.source, 'ai');
    expect(log.aiGenerated, isTrue);
    expect(TagService.decode(log.tagsJson), ['饮食', '工作日']);
    final auditRow = (await db.select(db.aiAuditLogs).get()).single;
    expect(auditRow.entityType, 'diet');
    expect(auditRow.entityId, res.entityId);
    final tagRows = await db.select(db.tags).get();
    expect(tagRows.map((t) => t.name), containsAll(['饮食', '工作日']));
    final rb = await audit.rollback(res.auditId);
    expect(rb.status, 'rolled_back');
    expect((await health.dietLogById(res.entityId))!.deletedAt, isNotNull);
  });

  test('AI createDietEntry：自定义食物 + 手动营养；无份量仅记录名称；非法参数拒绝', () async {
    await health.saveCustomFood(name: '自制便当', kcalPer100g: 150, proteinPer100g: 10, carbsPer100g: 15, fatPer100g: 6);
    final res = await executor.execute('createDietEntry', {
      'meal_type': 'dinner',
      'food_name': '自制便当',
      'amount_grams': 200,
    });
    final log = (await health.dietLogById(res.entityId))!;
    expect(log.localDate, '2026-12-19');
    expect(log.foodId, isNotNull);
    expect(log.kcal, closeTo(300, 0.01));
    expect(log.proteinG, closeTo(20, 0.01));
    expect(log.carbsG, closeTo(30, 0.01));
    expect(log.fatG, closeTo(12, 0.01));
    final bare = await executor.execute('createDietEntry', {'meal_type': 'snack', 'food_name': '朋友的零食'});
    expect((await health.dietLogById(bare.entityId))!.kcal, isNull);
    await expectLater(executor.execute('createDietEntry', {'meal_type': 'brunch', 'food_name': 'x'}), throwsA(isA<AiToolViolation>()));
    await expectLater(executor.execute('createDietEntry', {'meal_type': 'lunch', 'food_name': 'x', 'local_date': '2026-02-30'}), throwsA(isA<AiToolViolation>()));
    await expectLater(executor.execute('createDietEntry', {'meal_type': 'lunch', 'food_name': '  '}), throwsA(isA<AiToolViolation>()));
  });

  test('AI createExerciseEntry：按预设 MET + 体重估算、手动覆盖、审计回滚', () async {
    await health.saveTargets(const HealthTargets(weightKg: 70, targetKcal: 2000));
    final res = await executor.execute('createExerciseEntry', {
      'local_date': '2026-12-19',
      'activity_name': '跑步',
      'duration_min': 30,
      'distance_km': 5,
      'tags_json': ['运动'],
    });
    final log = (await health.exerciseLogById(res.entityId))!;
    expect(log.activityName, '跑步');
    expect(log.category, '有氧');
    expect(log.durationMin, 30);
    expect(log.met, 8.0);
    expect(log.caloriesBurned, closeTo(280.0, 0.05));
    expect(log.distanceKm, 5);
    expect(log.source, 'ai');
    expect(log.aiGenerated, isTrue);
    expect(TagService.decode(log.tagsJson), ['运动']);
    final res2 = await executor.execute('createExerciseEntry', {
      'activity_name': '自定义训练',
      'duration_min': 20,
      'met': 5,
      'calories_burned': 123.5,
    });
    final log2 = (await health.exerciseLogById(res2.entityId))!;
    expect(log2.met, 5);
    expect(log2.caloriesBurned, 123.5);
    await expectLater(executor.execute('createExerciseEntry', {'activity_name': '跑步', 'duration_min': 0}), throwsA(isA<AiToolViolation>()));
    await expectLater(executor.execute('createExerciseEntry', {'activity_name': '', 'duration_min': 10}), throwsA(isA<AiToolViolation>()));
    final rb = await audit.rollback(res.auditId);
    expect(rb.status, 'rolled_back');
    expect((await health.exerciseLogById(res.entityId))!.deletedAt, isNotNull);
  });

  test('AI 工具注册表：新增饮食/运动工具含白名单字段与审计，不含删除类工具', () {
    final diet = aiToolByName('createDietEntry')!;
    final ex = aiToolByName('createExerciseEntry')!;
    expect(diet.entityType, 'diet');
    expect(diet.allowedFields, containsAll(['meal_type', 'food_name', 'amount_grams']));
    expect(ex.entityType, 'exercise');
    expect(ex.allowedFields, containsAll(['activity_name', 'duration_min', 'met']));
    expect(diet.postCommitHooks, contains('enqueueEmbedding'));
    expect(aiToolRegistry.any((t) => t.name.toLowerCase().contains('delete')), isFalse);
  });
}