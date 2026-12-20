// ignore_for_file: avoid_print
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/semantic/data/semantic_index_service.dart';
import 'package:my_life/features/settings/data/backup_codec.dart';
import 'package:my_life/features/timeline/data/timeline_repository.dart';

/// Round 39 性能基准（可选运行，不属于默认 flutter test）：
///   flutter test --no-pub tool/round39_benchmark_test.dart
/// 记录 Round 38 全量加载 vs 窗口分页、备份 isolate、语义扫描的耗时。
void main() {
  test('benchmark: 时间轴窗口分页 vs 全量加载（1 万条流水）', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final start = DateTime(2026, 12, 19).subtract(const Duration(days: 999));
    await db.batch((b) {
      for (var i = 0; i < 10000; i++) {
        final day = DateTime(start.year, start.month, start.day + (i % 1000));
        final d = localDate(day);
        final ms = day.millisecondsSinceEpoch;
        b.insert(db.transactions, TransactionsCompanion.insert(
          kind: i % 10 == 0 ? 'income' : 'expense',
          amountCents: 100 + i,
          note: Value('note $i 午饭聚餐'),
          tagsJson: Value(i % 3 == 0 ? '["日常"]' : '["其他"]'),
          occurredAt: ms,
          localDate: d,
          createdAt: ms,
          updatedAt: ms,
        ));
      }
    });
    Future<int> fullLoad() async {
      final sw = Stopwatch()..start();
      final results = await Future.wait([
        (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get(),
        db.select(db.categories).get(),
        (db.select(db.todos)..where((t) => t.deletedAt.isNull())).get(),
        (db.select(db.journals)..where((j) => j.deletedAt.isNull())).get(),
      ]);
      final txns = results[0] as List<Transaction>;
      final out = <String>[];
      for (final t in txns) {
        out.add('${t.localDate}|${t.id}|${t.note ?? ''}|${TagService.decode(t.tagsJson).join(',')}');
      }
      out.sort((a, b) => b.compareTo(a));
      return sw.elapsedMicroseconds;
    }
    for (var r = 0; r < 3; r++) {
      final us = await fullLoad();
      print('[bench] old_full_load round=$r ms=${(us / 1000).toStringAsFixed(1)} rows=10000');
    }
    final repo = TimelineRepository(db, clock);
    for (var r = 0; r < 3; r++) {
      final sw = Stopwatch()..start();
      final page = await repo.loadInitial();
      print('[bench] window_initial round=$r ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} rows=${page.entries.length} hasMore=${page.hasMore}');
    }
    for (var r = 0; r < 2; r++) {
      final sw = Stopwatch()..start();
      final tags = await repo.loadAllTags();
      print('[bench] load_all_tags round=$r ms=${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} tags=${tags.length}');
    }
    final swAll = Stopwatch()..start();
    var total = 0;
    var pages = 0;
    var page = await repo.loadInitial();
    total += page.entries.length;
    pages++;
    while (page.hasMore && page.nextBeforeDate != null) {
      page = await repo.loadOlder(beforeDate: page.nextBeforeDate!);
      total += page.entries.length;
      pages++;
    }
    print('[bench] window_all_pages total_ms=${(swAll.elapsedMicroseconds / 1000).toStringAsFixed(1)} rows=$total pages=$pages');
    expect(total, 10000);
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('benchmark: 备份 isolate 打包/加密/解密（1 万条表数据）', () async {
    final rows = List<Map<String, dynamic>>.generate(10000, (i) => {
      'id': i,
      'note': 'note $i 午饭',
      'amountCents': 100 + i,
      'localDate': '2026-12-19',
      'tagsJson': '["日常"]',
    });
    final data = <String, dynamic>{
      'schema_version': 2,
      'exported_at': 123,
      'tables': {'transactions': rows},
    };
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    for (var r = 0; r < 2; r++) {
      final sw = Stopwatch()..start();
      final zip = await encodeBackupInIsolate(data);
      print('[bench] backup_zip_isolate round=$r ms=${sw.elapsedMilliseconds} bytes=${zip.length}');
      sw.reset();
      final enc = await encodeBackupInIsolate(data, key: key);
      print('[bench] backup_key_encrypt_isolate round=$r ms=${sw.elapsedMilliseconds} bytes=${enc.length}');
      sw.reset();
      final dec = await decodeBackupInIsolate(enc, key: key);
      print('[bench] backup_key_decrypt_isolate round=$r ms=${sw.elapsedMilliseconds} tables=${(dec['tables'] as Map).length}');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('benchmark: 语义 Dart 回退扫描（1 万条 x 512 维）', () {
    const dim = 512;
    final q = List<double>.filled(dim, 0.0);
    q[0] = 1.0;
    final vectors = <Uint8List>[];
    final keys = <String>[];
    final texts = <String>[];
    for (var i = 0; i < 10000; i++) {
      final v = Float32List(dim);
      v[i % dim] = 0.5;
      v[(i * 7) % dim] += 0.5;
      v[0] += 0.001;
      vectors.add(Uint8List.view(v.buffer));
      keys.add('transaction:${i % 9000}');
      texts.add('chunk $i');
    }
    final sw = Stopwatch()..start();
    final hits = scanEmbeddingCandidates(qvec: q, vectors: vectors, keys: keys, texts: texts, limit: 10, minScore: 0.1);
    print('[bench] semantic_scan_inline ms=${sw.elapsedMilliseconds} scanned=${vectors.length} hits=${hits.length}');
    expect(hits, isNotEmpty);
  });
}