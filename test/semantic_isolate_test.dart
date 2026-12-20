import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/semantic/data/semantic_index_service.dart';
import 'package:my_life/features/semantic/domain/chunking.dart' show bgeQueryPrefix;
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
  test('语义检索 Dart 回退：isolate 扫描与主 isolate 扫描一致（含过滤/软删）', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    final todo = TodoRepository(db, clock, tags);
    final embedder = _FixedEmbedder();
    final appleId = await ledger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: clock.now(), note: 'apple');
    final bananaId = await ledger.createTransaction(kind: 'expense', amountCents: 2000, occurredAt: clock.now(), note: 'banana');
    final todoId = await todo.create(title: 'apple todo');
    final indexer = SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: false, fallbackIsolateThreshold: 999);
    await indexer.indexEntity('transaction', appleId);
    await indexer.indexEntity('transaction', bananaId);
    await indexer.indexEntity('todo', todoId);
    final inline = await indexer.search('apple');
    final isolated = await SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: false, fallbackIsolateThreshold: 0).search('apple');
    expect(isolated.map((h) => '${h.entityType}:${h.entityId}').toList(), inline.map((h) => '${h.entityType}:${h.entityId}').toList());
    for (var i = 0; i < inline.length; i++) {
      expect(isolated[i].score, closeTo(inline[i].score, 1e-6));
    }
    expect(inline.first.entityType, 'transaction');
    expect(inline.first.entityId, appleId);
    final iso = SemanticIndexService(db: db, clock: clock, embedder: embedder, enableSqlVector: false, fallbackIsolateThreshold: 0);
    final onlyTodo = await iso.search('apple', entityTypes: {'todo'});
    expect(onlyTodo.map((h) => '${h.entityType}:${h.entityId}').toList(), ['todo:$todoId']);
    final excluded = await iso.search('apple', excludeKey: 'transaction:$appleId');
    expect(excluded.any((h) => h.entityType == 'transaction' && h.entityId == appleId), isFalse);
    await ledger.softDeleteTransaction(appleId);
    final afterDelete = await iso.search('apple');
    expect(afterDelete.any((h) => h.entityType == 'transaction' && h.entityId == appleId), isFalse);
    expect(afterDelete.any((h) => h.entityType == 'todo' && h.entityId == todoId), isTrue);
    await db.close();
  });

  test('scanEmbeddingCandidates：同一实体取最高分 chunk、minScore 过滤、limit 截断', () {
    final q = [1.0, 0.0, 0.0, 0.0];
    final vectors = [
      SemanticIndexService.f32ToBytes(const [0.5, 0.5, 0.0, 0.0]),
      SemanticIndexService.f32ToBytes(const [1.0, 0.0, 0.0, 0.0]),
      SemanticIndexService.f32ToBytes(const [0.0, 1.0, 0.0, 0.0]),
      SemanticIndexService.f32ToBytes(const [0.0, 0.0, 1.0, 0.0]),
    ];
    final keys = ['transaction:1', 'transaction:1', 'transaction:2', 'transaction:3'];
    final texts = ['chunk-low', 'chunk-high', 'banana', 'cherry'];
    final hits = scanEmbeddingCandidates(qvec: q, vectors: vectors, keys: keys, texts: texts, limit: 2, minScore: 0.5);
    expect(hits.length, 1);
    expect(hits.single[0], 'transaction:1');
    expect(hits.single[1], 'chunk-high');
    expect(hits.single[2], closeTo(1.0, 1e-6));
    final top = scanEmbeddingCandidates(qvec: q, vectors: vectors, keys: keys, texts: texts, limit: 1, minScore: 0.0);
    expect(top.length, 1);
    expect(top.single[0], 'transaction:1');
  });
}