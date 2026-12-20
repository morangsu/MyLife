import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/database/sqlite_vector_loader.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/semantic/data/semantic_index_service.dart';
import 'package:my_life/features/semantic/domain/chunking.dart';
import 'package:my_life/features/semantic/domain/embedder.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _FixedEmbedder implements Embedder {
  @override
  int get dimension => 4;
  @override
  String get modelVersion => 'fixed-4d';
  @override
  Future<List<double>> embed(String text) async {
    final lower = text.toLowerCase();
    final isQuery = text.startsWith(bgeQueryPrefix);
    if (isQuery) {
      // 单位向量，与 passage [1,0,0,0] 的余弦 = 0.9938837
      if (lower.contains('apple')) return const [0.9938837346736188, 0.1104315260748465, 0.0, 0.0];
      if (lower.contains('banana')) return const [0.0, 1.0, 0.0, 0.0];
      return const [0.0, 0.0, 0.0, 1.0];
    }
    if (lower.contains('apple')) return const [1.0, 0.0, 0.0, 0.0];
    if (lower.contains('banana')) return const [0.0, 1.0, 0.0, 0.0];
    if (lower.contains('cherry')) return const [0.0, 0.0, 1.0, 0.0];
    return const [0.0, 0.0, 0.0, 1.0];
  }
}

void main() {
  setUpAll(() {
    expect(ensureSqliteVectorLoaded(), isTrue);
  });

  test('sqlite_vector 扩展：Windows 宿主可加载', () {
    expect(ensureSqliteVectorLoaded(), isTrue);
  });

  test('sqlite_vector 路径与 Dart 余弦降级结果一致（排序/分数）且过滤软删', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    final todo = TodoRepository(db, clock, tags);
    final embedder = _FixedEmbedder();

    final appleId = await ledger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: clock.now(), note: 'apple');
    final bananaId = await ledger.createTransaction(kind: 'expense', amountCents: 2000, occurredAt: clock.now(), note: 'banana');
    final todoId = await todo.create(title: 'cherry todo');

    final sqlSvc = SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: true);
    await sqlSvc.indexEntity('transaction', appleId);
    await sqlSvc.indexEntity('transaction', bananaId);
    await sqlSvc.indexEntity('todo', todoId);

    final sqlHits = await sqlSvc.search('apple');
    expect(sqlSvc.sqlVectorReady, isTrue, reason: '应走 sqlite-vector 扩展');
    expect(sqlHits, isNotEmpty);
    expect(sqlHits.first.entityType, 'transaction');
    expect(sqlHits.first.entityId, appleId);
    expect(sqlHits.first.score, closeTo(0.9938837, 1e-3));

    final dartSvc = SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: false);
    final dartHits = await dartSvc.search('apple');
    expect(dartHits.map((h) => '${h.entityType}:${h.entityId}').toList(), sqlHits.map((h) => '${h.entityType}:${h.entityId}').toList());
    for (var i = 0; i < sqlHits.length; i++) {
      expect(sqlHits[i].score, closeTo(dartHits[i].score, 1e-3));
    }

    // 软删实体不参与检索
    await ledger.softDeleteTransaction(appleId);
    final afterDelete = await sqlSvc.search('apple');
    expect(afterDelete.any((h) => h.entityType == 'transaction' && h.entityId == appleId), isFalse);
    expect(afterDelete.any((h) => h.entityType == 'transaction' && h.entityId == bananaId), isTrue);

    // reindexAll 后仍可用
    final count = await sqlSvc.reindexAll();
    expect(count, greaterThan(0));
    final again = await sqlSvc.search('banana');
    expect(again.first.entityType, 'transaction');
    expect(again.first.entityId, bananaId);

    await db.close();
  });

  test('检索过滤：entityTypes、excludeKey（SQL 路径与 Dart 降级一致）', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    final todo = TodoRepository(db, clock, tags);
    final embedder = _FixedEmbedder();
    final appleId = await ledger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: clock.now(), note: 'apple');
    await ledger.createTransaction(kind: 'expense', amountCents: 2000, occurredAt: clock.now(), note: 'banana');
    final todoId = await todo.create(title: 'apple todo');
    for (final useSql in [true, false]) {
      final svc = SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: useSql);
      await svc.indexEntity('transaction', appleId);
      await svc.indexEntity('todo', todoId);
      final todoOnly = await svc.search('apple', entityTypes: {'todo'}, limit: 5);
      expect(todoOnly.every((h) => h.entityType == 'todo'), isTrue);
      expect(todoOnly.any((h) => h.entityId == todoId), isTrue);
      final excluded = await svc.search('apple', excludeKey: 'transaction:${appleId}', limit: 5);
      expect(excluded.any((h) => h.entityType == 'transaction' && h.entityId == appleId), isFalse);
      expect(excluded.any((h) => h.entityType == 'todo'), isTrue);
      final hit = await svc.findSimilarText('apple 10.00 2026-12-18', entityTypes: {'transaction'}, minScore: 0.5, limit: 3);
      expect(hit, isNotEmpty);
      expect(hit.first.entityType, 'transaction');
      expect(hit.first.entityId, appleId);
    }
    await db.close();
  });

  test('findSimilarToEntity：排除自身并返回相似实体', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final ledger = LedgerRepository(db, clock, TagService(db));
    final embedder = _FixedEmbedder();
    final a = await ledger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: clock.now(), note: 'apple');
    final b = await ledger.createTransaction(kind: 'expense', amountCents: 1200, occurredAt: clock.now(), note: 'apple juice');
    final svc = SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: true);
    await svc.indexEntity('transaction', a);
    await svc.indexEntity('transaction', b);
    final hits = await svc.findSimilarToEntity('transaction', a, minScore: 0.5);
    expect(hits.any((h) => h.entityId == a), isFalse);
    expect(hits.any((h) => h.entityId == b), isTrue);
    expect(hits.first.score, greaterThan(0.5));
    await db.close();
  });
}
