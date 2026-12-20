import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/health/data/health_repository.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/cloud_object_storage.dart';
import 'package:my_life/features/sync/data/incremental_sync_engine.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _CasStorage implements CloudObjectStorage {
  final Map<String, Uint8List> objects = {};
  final Map<String, String> versions = {};
  final List<String> deletes = [];
  int _n = 0;
  @override
  Future<Uint8List?> readObject(String name) async => objects[name] == null ? null : Uint8List.fromList(objects[name]!);
  @override
  Future<CloudObjectRecord?> readObjectRecord(String name) async {
    final b = objects[name];
    return b == null ? null : CloudObjectRecord(Uint8List.fromList(b), versions[name]);
  }
  @override
  Future<void> writeObject(String name, Uint8List bytes) async {
    objects[name] = Uint8List.fromList(bytes);
    versions[name] = 'v${++_n}';
  }
  @override
  Future<bool> writeObjectCas(String name, Uint8List bytes, String? expectedVersion) async {
    final current = versions[name];
    if (expectedVersion == null) {
      if (current != null) return false;
    } else if (current != expectedVersion) {
      return false;
    }
    objects[name] = Uint8List.fromList(bytes);
    versions[name] = 'v${++_n}';
    return true;
  }
  @override
  Future<bool> deleteObject(String name) async {
    deletes.add(name);
    versions.remove(name);
    return objects.remove(name) != null;
  }
}

class _MemStorage extends CloudObjectStorage {
  final Map<String, Uint8List> objects = {};
  final List<String> writes = [];
  final List<String> reads = [];
  @override
  Future<Uint8List?> readObject(String name) async {
    reads.add(name);
    final b = objects[name];
    return b == null ? null : Uint8List.fromList(b);
  }
  @override
  Future<void> writeObject(String name, Uint8List bytes) async {
    writes.add(name);
    objects[name] = Uint8List.fromList(bytes);
  }
}

final _key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));

IncrementalSyncEngine _casEngine(AppDatabase db, _CasStorage storage, String device, FakeClock clock) => IncrementalSyncEngine(
      db: db,
      clock: clock,
      storage: storage,
      syncKey: _key,
      deviceIdOverride: device,
      compactionDeltaThreshold: 2,
      compactionBytesThreshold: 1 << 30,
    );

IncrementalSyncEngine _engine(AppDatabase db, _MemStorage storage, String device) => IncrementalSyncEngine(
      db: db,
      clock: FakeClock(DateTime(2026, 12, 19, 12)),
      storage: storage,
      syncKey: _key,
      deviceIdOverride: device,
    );

class _SeedIds {
  final int catId;
  final int txnId;
  final int todoId;
  final int journalId;
  final int foodId;
  const _SeedIds({required this.catId, required this.txnId, required this.todoId, required this.journalId, required this.foodId});
}

Future<_SeedIds> _seed(AppDatabase db, FakeClock clock) async {
  final tags = TagService(db);
  final ledger = LedgerRepository(db, clock, tags);
  final todo = TodoRepository(db, clock, tags);
  final journal = JournalRepository(db, clock, tags);
  final health = HealthRepository(db, clock, tags, AppSettingsService(db, clock));
  final catId = await ledger.addCategory('餐饮');
  final txnId = await ledger.createTransaction(kind: 'expense', amountCents: 3550, occurredAt: clock.now(), categoryId: catId, note: '午饭', tags: const ['日常']);
  await ledger.upsertBudget(month: '2026-12', categoryId: catId, limitCents: 100000);
  await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 300000);
  final todoId = await todo.create(title: '写周报', dueAt: DateTime(2026, 12, 20, 9), tags: const ['工作']);
  await todo.addSubtask(todoId, '整理数据');
  final journalId = await journal.saveForDate(date: '2026-12-19', content: '今天很充实', tags: const ['日常']);
  final foodId = await health.saveCustomFood(name: '自制便当', kcalPer100g: 150, proteinPer100g: 10, carbsPer100g: 15, fatPer100g: 6);
  await health.createDietLog(localDate: '2026-12-19', mealType: 'lunch', foodId: foodId, foodName: '自制便当', amountGrams: 200, kcal: 300, proteinG: 20, carbsG: 30, fatG: 12);
  await health.createExerciseLog(localDate: '2026-12-19', activityName: '跑步', durationMin: 30, met: 8, caloriesBurned: 280);
  return _SeedIds(catId: catId, txnId: txnId, todoId: todoId, journalId: journalId, foodId: foodId);
}

Future<List<Map<String, dynamic>>> _rows(AppDatabase db, String table) async {
  final r = await db.customSelect('SELECT * FROM "$table"').get();
  return [for (final e in r) Map<String, dynamic>.from(e.data)];
}

void main() {
  test('基线同步：A 初始化基线，B 拉取基线并重映射引用；增量只上传 delta', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    await _seed(a, clock);
    // B 预先存在本地分类，使加载基线时本地 ID 与 A 不同，用于验证引用重映射
    await LedgerRepository(b, clock, TagService(b)).addCategory('本地已有分类');
    final ea = _engine(a, storage, 'device-a');
    final eb = _engine(b, storage, 'device-b');

    final r1 = await ea.sync();
    expect(r1.bootstrapped, isTrue);
    expect(storage.objects.keys, containsAll(['base-1.bin', 'manifest.bin']));
    expect(storage.writes, ['base-1.bin', 'manifest.bin']);

    storage.writes.clear();
    final r2 = await eb.sync();
    expect(r2.bootstrapped, isFalse);
    expect(r2.uploadedDelta, isTrue, reason: 'B 本地已有分类作为新增 delta 上传');
    expect(storage.writes.length, 2);
    expect(storage.writes.any((w) => w.startsWith('base-')), isFalse);
    storage.writes.clear();
    await ea.sync(); // A 拉取 B 的本地分类
    expect((await _rows(a, 'categories')).any((e) => e['name'] == '本地已有分类'), isTrue);

    for (final table in ['categories', 'tags', 'foods', 'todos', 'transactions', 'todo_subtasks', 'budgets', 'journals', 'diet_logs', 'exercise_logs']) {
      expect((await _rows(b, table)).length, (await _rows(a, table)).length, reason: table);
    }
    // 引用重映射：分类、子任务、饮食日志到自定义食物
    final aCat = (await _rows(a, 'categories')).firstWhere((e) => e['name'] == '餐饮');
    final bCat = (await _rows(b, 'categories')).firstWhere((e) => e['name'] == '餐饮');
    final bTxn = (await _rows(b, 'transactions')).single;
    expect(bTxn['category_id'], bCat['id']);
    expect(bTxn['category_id'], isNot(aCat['id']));
    expect(storage.writes, isEmpty, reason: 'A 拉取 B 分类后无新增变化不应再上传');
    final bTodo = (await _rows(b, 'todos')).single;
    expect((await _rows(b, 'todo_subtasks')).single['todo_id'], bTodo['id']);
    final bFood = (await _rows(b, 'foods')).single;
    expect((await _rows(b, 'diet_logs')).single['food_id'], bFood['id']);
    final aTxns = await _rows(a, 'transactions');
    expect(aTxns.single['category_id'], aCat['id']);

    // A 修改一条流水备注 → 仅上传一个 delta + manifest，不重传 base
    storage.writes.clear();
    await a.customStatement('UPDATE transactions SET note = ? WHERE id = ?', ['晚饭', aTxns.single['id']]);
    final r3 = await ea.sync();
    expect(r3.uploadedDelta, isTrue);
    expect(r3.uploadedOps, 1);
    expect(storage.writes.length, 2);
    expect(storage.writes.any((w) => w.startsWith('base-')), isFalse);
    final deltaWrite = storage.writes.firstWhere((w) => w.startsWith('delta-'));
    expect(deltaWrite, contains('device-a'));
    expect(storage.writes[1], 'manifest.bin');

    final r4 = await eb.sync();
    expect(r4.appliedOps, greaterThanOrEqualTo(1));
    expect(r4.uploadedDelta, isFalse);
    expect(r4.conflicts, 0);
    expect((await _rows(b, 'transactions')).single['note'], '晚饭');
    await a.close();
    await b.close();
  });

  test('并发编辑不同字段：双方修改合并保留', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    await _seed(a, clock);
    final ea = _engine(a, storage, 'device-a');
    final eb = _engine(b, storage, 'device-b');
    await ea.sync();
    await eb.sync();
    final aTxn = (await _rows(a, 'transactions')).single;
    final bTxn = (await _rows(b, 'transactions')).single;
    await a.customStatement('UPDATE transactions SET note = ? WHERE id = ?', ['A改备注', aTxn['id']]);
    await b.customStatement('UPDATE transactions SET amount_cents = ? WHERE id = ?', [4550, bTxn['id']]);
    await ea.sync();
    final rb = await eb.sync();
    expect(rb.conflicts, 0);
    final bAfter = (await _rows(b, 'transactions')).single;
    expect(bAfter['note'], 'A改备注');
    expect(bAfter['amount_cents'], 4550);
    expect(rb.uploadedDelta, isTrue);
    final ra = await ea.sync();
    expect(ra.appliedOps, greaterThanOrEqualTo(1));
    final aAfter = (await _rows(a, 'transactions')).single;
    expect(aAfter['note'], 'A改备注');
    expect(aAfter['amount_cents'], 4550);
    await a.close();
    await b.close();
  });

  test('并发修改同一字段：按 (rev, deviceId) 决胜并最终收敛', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    await _seed(a, clock);
    final ea = _engine(a, storage, 'device-a');
    final eb = _engine(b, storage, 'device-b');
    await ea.sync();
    await eb.sync();
    final aTxn = (await _rows(a, 'transactions')).single;
    final bTxn = (await _rows(b, 'transactions')).single;
    await a.customStatement('UPDATE transactions SET note = ? WHERE id = ?', ['来自A', aTxn['id']]);
    await b.customStatement('UPDATE transactions SET note = ? WHERE id = ?', ['来自B', bTxn['id']]);
    await ea.sync(); // A 上传 rev+1
    final rb = await eb.sync(); // B 应用 A 冲突，本地 gid/device-b 胜出
    expect(rb.conflicts, greaterThanOrEqualTo(1));
    expect(rb.conflictDetails, isNotEmpty);
    expect(rb.conflictDetails.first.table, 'transactions');
    expect(rb.conflictDetails.first.fields, contains('note'));
    expect(rb.conflictDetails.first.winner, 'local');
    expect((await _rows(b, 'transactions')).single['note'], '来自B');
    expect(rb.uploadedDelta, isTrue, reason: '冲突合并结果需再发布');
    await ea.sync(); // A 拉取 B 的胜出值
    expect((await _rows(a, 'transactions')).single['note'], '来自B');
    expect((await _rows(b, 'transactions')).single['note'], '来自B');
    await ea.sync();
    await eb.sync();
    expect((await _rows(a, 'transactions')).single['note'], '来自B');
    await a.close();
    await b.close();
  });

  test('并发删除 vs 编辑：编辑较新/决胜时保留并复活，双方收敛', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    final ids = await _seed(a, clock);
    final ea = _engine(a, storage, 'device-a');
    final eb = _engine(b, storage, 'device-b');
    await ea.sync();
    await eb.sync();
    final bJournal = (await _rows(b, 'journals')).single;
    await a.customStatement('DELETE FROM journals WHERE id = ?', [ids.journalId]);
    await b.customStatement('UPDATE journals SET content = ? WHERE id = ?', ['B保留编辑', bJournal['id']]);
    await ea.sync();
    final rb = await eb.sync();
    expect(rb.conflicts, greaterThanOrEqualTo(1));
    expect(rb.uploadedDelta, isTrue);
    await ea.sync();
    final aRows = await _rows(a, 'journals');
    final bRows = await _rows(b, 'journals');
    expect(aRows.single['content'], 'B保留编辑');
    expect(bRows.single['content'], 'B保留编辑');
    await a.close();
    await b.close();
  });

  test('并发新建同自然键（同名分类）：两端收敛到同一行与同一 gid', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    await _seed(a, clock);
    final ea = _engine(a, storage, 'device-a');
    final eb = _engine(b, storage, 'device-b');
    await ea.sync();
    await eb.sync();
    final tagsA = TagService(a);
    final tagsB = TagService(b);
    await LedgerRepository(a, clock, tagsA).addCategory('共同分类');
    await LedgerRepository(b, clock, tagsB).addCategory('共同分类');
    await ea.sync();
    await eb.sync();
    await ea.sync();
    await eb.sync();
    await ea.sync();
    final ac = (await _rows(a, 'categories')).where((e) => e['name'] == '共同分类').toList();
    final bc = (await _rows(b, 'categories')).where((e) => e['name'] == '共同分类').toList();
    expect(ac.length, 1);
    expect(bc.length, 1);
    final aGid = (await a.select(a.syncItems).get()).firstWhere((s) => s.entityType == 'categories' && s.localKey == '${ac.single['id']}').gid;
    final bGid = (await b.select(b.syncItems).get()).firstWhere((s) => s.entityType == 'categories' && s.localKey == '${bc.single['id']}').gid;
    expect(bGid, aGid);
    await a.close();
    await b.close();
  });

  test('已有本地旧数据加入远端基线：按自然键匹配不重复，并保留本地差异上传', () async {
    final storage = _MemStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    await _seed(a, clock);
    // B 在未接同步前已有相同自然键的数据（分类/流水），但有一个字段不同
    final bTags = TagService(b);
    final bLedger = LedgerRepository(b, clock, bTags);
    final bCat = await bLedger.addCategory('餐饮');
    await bLedger.createTransaction(kind: 'expense', amountCents: 3550, occurredAt: clock.now(), categoryId: bCat, note: '午饭', tags: const ['日常']);
    await bLedger.upsertBudget(month: '2026-12', categoryId: bCat, limitCents: 100000);
    await bLedger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 300000);
    await b.customStatement('UPDATE transactions SET note = ? WHERE id = 1', ['B本地备注']);
    final ea = _engine(a, storage, 'device-a');
    final eb = _engine(b, storage, 'device-b');
    await ea.sync();
    final rb = await eb.sync();
    // 基线匹配后 B 只剩本地差异需要发布；不产生重复交易
    expect(rb.uploadedDelta, isTrue);
    expect((await _rows(b, 'transactions')).length, 1);
    expect((await _rows(b, 'transactions')).single['note'], 'B本地备注');
    await ea.sync();
    expect((await _rows(a, 'transactions')).length, 1);
    expect((await _rows(a, 'transactions')).single['note'], 'B本地备注');
    expect((await _rows(a, 'categories')).length, 1);
    await a.close();
    await b.close();
  });

  test('增量压缩：达到阈值后提升 generation、清理旧基线与 delta，第二设备接入并继续同步', () async {
    final storage = _CasStorage();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final a = AppDatabase.memory();
    final b = AppDatabase.memory();
    final tagsA = TagService(a);
    await JournalRepository(a, clock, tagsA).saveForDate(date: '2026-12-19', content: 'v1');
    final ea = _casEngine(a, storage, 'device-a', clock);
    final r1 = await ea.sync();
    expect(r1.bootstrapped, isTrue);
    await a.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['v2']);
    final r2 = await ea.sync();
    expect(r2.uploadedDelta, isTrue);
    expect(r2.generation, 1, reason: '1 条 delta 未达阈值');
    await a.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['v3']);
    final r3 = await ea.sync();
    expect(r3.generation, 2, reason: '第 2 条 delta 后压缩到 generation 2');
    expect(storage.objects.containsKey('base-1.bin'), isFalse);
    expect(storage.objects.containsKey('base-2-device-a.bin'), isTrue);
    expect(storage.deletes, containsAll(['base-1.bin']));
    expect(storage.objects.keys.where((k) => k.startsWith('delta-1-')), isEmpty);
    final gen = await AppSettingsService(a, clock).getInt(IncrementalSyncEngine.generationKey);
    expect(gen, 2);

    final eb = _casEngine(b, storage, 'device-b', clock);
    final rb = await eb.sync();
    expect(rb.bootstrapped, isFalse);
    expect(rb.uploadedDelta, isFalse);
    expect((await b.select(b.journals).get()).single.content, 'v3');
    await b.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['v4-from-b']);
    final rb2 = await eb.sync();
    expect(rb2.uploadedDelta, isTrue);
    expect(rb2.generation, 2);
    await ea.sync();
    expect((await a.select(a.journals).get()).single.content, 'v4-from-b');
    await a.close();
    await b.close();
  });
}