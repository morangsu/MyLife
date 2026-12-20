import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/semantic/data/semantic_index_service.dart';
import 'package:my_life/features/semantic/domain/chunking.dart';
import 'package:my_life/features/semantic/domain/embedder.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

/// 关键词袋向量（确定性）：用于验证索引/检索链路与查询前缀，不依赖 ONNX 运行时。
class FakeEmbedder implements Embedder {
  final List<String> seen = [];
  static const keywords = ['午饭', '交通', '书店', '水电费', '餐饮', '晚饭'];

  @override
  int get dimension => keywords.length;

  @override
  String get modelVersion => 'fake-v1';

  @override
  Future<List<double>> embed(String text) async {
    seen.add(text);
    final v = List<double>.filled(keywords.length, 0);
    for (var i = 0; i < keywords.length; i++) {
      if (text.contains(keywords[i])) v[i] = 1;
    }
    final norm = math.sqrt(v.fold<double>(0, (a, b) => a + b * b));
    if (norm > 0) {
      for (var i = 0; i < v.length; i++) {
        v[i] /= norm;
      }
    }
    return v;
  }
}

void main() {
  group('chunkText', () {
    test('空文本 → 空；空白文本 → 空', () {
      expect(chunkText(''), isEmpty);
      expect(chunkText('   '), isEmpty);
    });

    test('短文本单片，hash 为 64 位十六进制 SHA-256', () {
      final chunks = chunkText('午饭 餐饮');
      expect(chunks, hasLength(1));
      expect(chunks.first.text, '午饭 餐饮');
      expect(chunks.first.hash.length, 64);
    });

    test('超长文本切片，每片不超过 maxChars，优先断句，重复片去重', () {
      final unique = chunkText(List.generate(100, (i) => '段落 $i 内容不同。').join(), maxChars: 60);
      expect(unique.length, greaterThan(2));
      for (final c in unique) {
        expect(c.text.runes.length, lessThanOrEqualTo(60));
      }
      expect(unique.map((c) => c.hash).toSet().length, unique.length);

      // 重复文本切出的片段相同 → 按 chunk_hash 去重为 1 片
      final repeated = List.filled(100, '哈哈哈哈。').join(); // 500 字符
      final chunks = chunkText(repeated, maxChars: 50);
      expect(chunks.length, 1);
      expect(chunks.first.text.runes.length, lessThanOrEqualTo(50));
    });

    test('非法参数拒绝', () {
      expect(() => chunkText('x', maxChars: 0), throwsArgumentError);
      expect(() => chunkText('x', maxChars: 10, overlap: 10), throwsArgumentError);
    });
  });

  test('f32 字节编码往返', () {
    final bytes = SemanticIndexService.f32ToBytes([0.25, -1.5, 3.0]);
    expect(bytes.length, 12);
    final back = SemanticIndexService.f32FromBytes(bytes);
    expect(back[0], closeTo(0.25, 1e-6));
    expect(back[1], closeTo(-1.5, 1e-6));
    expect(back[2], closeTo(3.0, 1e-6));
  });

  group('SemanticIndexService', () {
    late AppDatabase db;
    late FakeClock clock;
    late TagService tags;
    late LedgerRepository ledger;
    late TodoRepository todo;
    late JournalRepository journal;
    late FakeEmbedder embedder;
    late SemanticIndexService semantic;

    setUp(() {
      db = AppDatabase.memory();
      clock = FakeClock(DateTime(2026, 12, 18, 12));
      tags = TagService(db);
      ledger = LedgerRepository(db, clock, tags);
      todo = TodoRepository(db, clock, tags);
      journal = JournalRepository(db, clock, tags);
      embedder = FakeEmbedder();
      semantic = SemanticIndexService(db: db, clock: clock, embedder: embedder);
    });

    tearDown(() async => db.close());

    test('索引三模块并语义检索；查询侧加 BGE 前缀，passage 侧不加', () async {
      final cat = await ledger.addCategory('餐饮');
      final txnLunch = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), note: '午饭', categoryId: cat);
      final txnTraffic = await ledger.createTransaction(kind: 'expense', amountCents: 2000, occurredAt: clock.now(), note: '打车 交通');
      final j = await journal.saveForDate(date: '2026-12-18', content: '今天去了书店');
      final td = await todo.create(title: '交水电费');

      embedder.seen.clear();
      expect(await semantic.indexEntity('transaction', txnLunch), 1);
      expect(await semantic.indexEntity('transaction', txnTraffic), 1);
      expect(await semantic.indexEntity('journal', j), 1);
      expect(await semantic.indexEntity('todo', td), 1);
      // passage 侧文本不含查询指令前缀
      expect(embedder.seen.where((s) => s.startsWith(bgeQueryPrefix)), isEmpty);
      expect(embedder.seen.any((s) => s.contains('午饭')), isTrue);
      expect(embedder.seen.any((s) => s.contains('书店')), isTrue);
      expect(await semantic.countEmbeddings(), 4);
      expect(await semantic.countIndexableEntities(), 4);

      final lunchHits = await semantic.search('午饭');
      expect(lunchHits.first.entityType, 'transaction');
      expect(lunchHits.first.entityId, txnLunch);
      expect(lunchHits.first.score, greaterThan(0));
      expect(embedder.seen.last, '${bgeQueryPrefix}午饭');

      final bookHits = await semantic.search('书店');
      expect(bookHits.first.entityType, 'journal');
      expect(bookHits.first.entityId, j);

      final todoHits = await semantic.search('水电费');
      expect(todoHits.first.entityType, 'todo');
      expect(todoHits.first.entityId, td);

      final trafficHits = await semantic.search('交通');
      expect(trafficHits.first.entityId, txnTraffic);
      expect(trafficHits.any((h) => h.entityId == txnLunch), isFalse);

      expect(await semantic.search('毫无关系xyz'), isEmpty);
      expect(await semantic.search('   '), isEmpty);
    });

    test('实体更新后重索引：旧 chunk 不残留；chunk_hash 未变复用旧向量', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), note: '午饭');
      expect(await semantic.indexEntity('transaction', id), 1);
      expect((await semantic.search('午饭')).first.entityId, id);

      final seenBefore = embedder.seen.length;
      expect(await semantic.indexEntity('transaction', id), 1);
      expect(embedder.seen.length, seenBefore, reason: 'chunk_hash 未变应复用旧向量');

      clock.advance(const Duration(seconds: 1));
      await ledger.updateTransaction(id: id, note: '晚饭', tags: []);
      expect(await semantic.indexEntity('transaction', id), 1);
      final rows = await (db.select(db.embeddings)..where((e) => e.entityId.equals(id))).get();
      expect(rows, hasLength(1));
      expect(rows.first.chunkText, contains('晚饭'));
      expect(await semantic.search('晚饭'), isNotEmpty);
      expect((await semantic.search('午饭')).where((h) => h.entityId == id), isEmpty);
    });

    test('软删除实体不参与检索（join 主表过滤 deleted_at IS NULL）', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 2000, occurredAt: clock.now(), note: '交通');
      await semantic.indexEntity('transaction', id);
      expect(await semantic.search('交通'), isNotEmpty);
      await ledger.softDeleteTransaction(id);
      expect(await semantic.search('交通'), isEmpty);
      // 软删除重新索引 → 清理向量
      expect(await semantic.indexEntity('transaction', id), 0);
      expect(await semantic.countEmbeddings(), 0);
    });

    test('reindexAll 覆盖全部活跃实体并跳过软删除', () async {
      final a = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), note: '午饭');
      final b = await ledger.createTransaction(kind: 'expense', amountCents: 2000, occurredAt: clock.now(), note: '交通');
      final c = await todo.create(title: '交水电费');
      final d = await journal.saveForDate(date: '2026-12-18', content: '今天去了书店');
      await ledger.softDeleteTransaction(b);
      final total = await semantic.reindexAll();
      expect(total, await semantic.countEmbeddings());
      expect(total, 3); // 软删除的 b 不计入
      expect(await semantic.countIndexableEntities(), 3);
      expect(await semantic.search('交通'), isEmpty);
      expect((await semantic.search('午饭')).first.entityId, a);
      expect((await semantic.search('水电费')).first.entityId, c);
      expect((await semantic.search('书店')).first.entityId, d);
    });

    test('Agent/budget 等未索引实体类型返回 0；不存在的实体返回 0', () async {
      expect(await semantic.indexEntity('transaction', 99999), 0);
      expect(await semantic.indexEntity('budget', 1), 0);
    });
  });
}
