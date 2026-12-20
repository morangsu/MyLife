import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../health/domain/health_models.dart';
import '../domain/chunking.dart';
import '../domain/embedder.dart';

/// 语义索引与检索（§5.5 / §6.3）：
/// - 索引三模块实体（transaction / todo / journal）文本 chunk → BGE 向量 → embeddings 表（float32 BLOB，512 维）
/// - 同实体先删旧 chunks 再写新 chunks（同事务）；chunk_hash 未变则复用旧向量不重算
/// - 检索：query 侧加 BGE 中文指令前缀，Dart 侧余弦全量扫描（sqlite_vector 未接入前的降级路径，§12）；
///   一律 join 主表过滤 deleted_at IS NULL
class SemanticIndexService {
  final AppDatabase db;
  final Clock clock;
  final Embedder embedder;

  /// 是否允许使用 sqlite-vector 扩展做 SQL 侧全量扫描（失败自动降级 Dart 余弦）。
  final bool enableSqlVector;

  /// Dart 余弦回退扫描的 isolate 阈值：向量行数达到该值后在后台 isolate 扫描，避免阻塞 UI。
  final int fallbackIsolateThreshold;
  bool _vectorInitAttempted = false;
  bool _vectorReady = false;

  SemanticIndexService({
    required this.db,
    required this.clock,
    required this.embedder,
    this.enableSqlVector = true,
    this.fallbackIsolateThreshold = 64,
  });

  /// 当前是否已启用 sqlite-vector 路径（供管理页/测试观测）。
  bool get sqlVectorReady => _vectorReady;

  Future<bool> _ensureVectorReady() async {
    if (!enableSqlVector) return false;
    if (_vectorInitAttempted) return _vectorReady;
    _vectorInitAttempted = true;
    try {
      await db.customStatement(
        "SELECT vector_init('embeddings', 'embedding', 'type=FLOAT32,dimension=${embedder.dimension},distance=COSINE,normalized=1')",
      );
      _vectorReady = true;
    } catch (e) {
      _vectorReady = false;
      if (kDebugMode) debugPrint('[perf] sqlite_vector init failed: $e');
    }
    return _vectorReady;
  }

  Future<String> _textFor(String entityType, int entityId) async {
    switch (entityType) {
      case 'transaction':
        final t = await (db.select(db.transactions)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (t == null || t.deletedAt != null) return '';
        String? cat;
        if (t.categoryId != null) {
          final c = await (db.select(db.categories)..where((x) => x.id.equals(t.categoryId!))).getSingleOrNull();
          cat = c?.name;
        }
        final tags = TagService.decode(t.tagsJson);
        final money = Money.cents(t.amountCents).format(symbol: true);
        final lines = <String>[
          if (cat != null) '分类：$cat',
          if (t.subtype == 'credit_card_repayment')
            '信用卡还款 $money'
          else if (t.kind == 'income')
            '收入 $money'
          else if (t.kind == 'expense')
            '支出 $money'
          else
            '转账 $money',
          if (t.note != null && t.note!.isNotEmpty) t.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${t.localDate}',
        ];
        return lines.join('\n');
      case 'journal':
        final j = await (db.select(db.journals)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (j == null || j.deletedAt != null) return '';
        final tags = TagService.decode(j.tagsJson);
        return [
          j.content,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${j.localDate}',
        ].join('\n');
      case 'todo':
        final x = await (db.select(db.todos)..where((t) => t.id.equals(entityId))).getSingleOrNull();
        if (x == null || x.deletedAt != null) return '';
        final tags = TagService.decode(x.tagsJson);
        return [
          x.title,
          if (x.note != null && x.note!.isNotEmpty) x.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
        ].join('\n');
      case 'diet':
        final d = await (db.select(db.dietLogs)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (d == null || d.deletedAt != null) return '';
        final tags = TagService.decode(d.tagsJson);
        return [
          '饮食：${mealTypeLabel(d.mealType)}',
          d.foodName,
          if (d.amountGrams != null) '份量：${d.amountGrams}g',
          if (d.kcal != null) '热量：约 ${d.kcal!.round()} 千卡',
          if (d.note != null && d.note!.isNotEmpty) d.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${d.localDate}',
        ].join('\n');
      case 'exercise':
        final e = await (db.select(db.exerciseLogs)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (e == null || e.deletedAt != null) return '';
        final tags = TagService.decode(e.tagsJson);
        return [
          '运动：${e.activityName}',
          '时长：${e.durationMin} 分钟',
          if (e.caloriesBurned != null) '消耗：约 ${e.caloriesBurned!.round()} 千卡',
          if (e.distanceKm != null) '距离：${e.distanceKm} 公里',
          if (e.note != null && e.note!.isNotEmpty) e.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${e.localDate}',
        ].join('\n');
      default:
        return '';
    }
  }

  /// 索引/重索引单个实体；实体已删除或无文本 → 清理旧 embeddings 并返回 0。
  Future<int> indexEntity(String entityType, int entityId) async {
    final text = await _textFor(entityType, entityId);
    final existing = await (db.select(db.embeddings)
          ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId)))
        .get();
    if (text.trim().isEmpty) {
      if (existing.isNotEmpty) {
        await (db.delete(db.embeddings)
              ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId)))
            .go();
      }
      return 0;
    }
    final chunks = chunkText(text);
    final existingByHash = {for (final e in existing) e.chunkHash: e};
    final rows = <EmbeddingsCompanion>[];
    for (final c in chunks) {
      final old = existingByHash[c.hash];
      final Uint8List bytes;
      if (old != null) {
        bytes = old.embedding;
      } else {
        // passage 侧不加查询指令前缀
        final vec = await embedder.embed(c.text);
        bytes = f32ToBytes(vec);
      }
      rows.add(EmbeddingsCompanion.insert(
        entityType: entityType,
        entityId: entityId,
        chunkHash: c.hash,
        chunkText: c.text,
        embedding: bytes,
        modelVersion: embedder.modelVersion,
        updatedAt: clock.now().millisecondsSinceEpoch,
      ));
    }
    await db.transaction(() async {
      await (db.delete(db.embeddings)
            ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId)))
          .go();
      for (final row in rows) {
        await db.into(db.embeddings).insert(row);
      }
    });
    return rows.length;
  }

  /// 全量重建索引（清空后重建所有活跃实体）。
  Future<int> reindexAll() async {
    final txns = await (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
    final todos = await (db.select(db.todos)..where((t) => t.deletedAt.isNull())).get();
    final journals = await (db.select(db.journals)..where((j) => j.deletedAt.isNull())).get();
    final diets = await (db.select(db.dietLogs)..where((d) => d.deletedAt.isNull())).get();
    final exercises = await (db.select(db.exerciseLogs)..where((e) => e.deletedAt.isNull())).get();
    await db.delete(db.embeddings).go();
    var total = 0;
    for (final t in txns) {
      total += await indexEntity('transaction', t.id);
    }
    for (final t in todos) {
      total += await indexEntity('todo', t.id);
    }
    for (final j in journals) {
      total += await indexEntity('journal', j.id);
    }
    for (final d in diets) {
      total += await indexEntity('diet', d.id);
    }
    for (final e in exercises) {
      total += await indexEntity('exercise', e.id);
    }
    return total;
  }

  Future<int> countEmbeddings() async {
    final rows = await db.select(db.embeddings).get();
    return rows.length;
  }

  Future<int> countIndexableEntities() async {
    final txns = await (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
    final todos = await (db.select(db.todos)..where((t) => t.deletedAt.isNull())).get();
    final journals = await (db.select(db.journals)..where((j) => j.deletedAt.isNull())).get();
    final diets = await (db.select(db.dietLogs)..where((d) => d.deletedAt.isNull())).get();
    final exercises = await (db.select(db.exerciseLogs)..where((e) => e.deletedAt.isNull())).get();
    return txns.length + todos.length + journals.length + diets.length + exercises.length;
  }

  /// 语义检索：query 编码（加指令前缀）→ 活跃实体/类型/排除下推到 SQL → 余弦 → 每实体取最高分 chunk → Top-N。
  /// [entityTypes] 限定实体类型；[excludeKey] 形如 "transaction:12" 排除某实体。
  Future<List<SemanticHit>> search(
    String query, {
    int limit = 10,
    double minScore = 0.01,
    Set<String>? entityTypes,
    String? excludeKey,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final sw = Stopwatch()..start();
    final qvec = await embedder.embed('$bgeQueryPrefix$q');
    return _searchByVector(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey, sw: sw);
  }

  /// 用一段自然语言（如 OCR 商户 + 金额 + 日期）找相似活跃实体（语义查重 / 推荐）。
  Future<List<SemanticHit>> findSimilarText(
    String text, {
    int limit = 5,
    double minScore = 0.5,
    Set<String>? entityTypes,
    String? excludeKey,
  }) async {
    final t = text.trim();
    if (t.isEmpty) return const [];
    final sw = Stopwatch()..start();
    final vec = await embedder.embed('$bgeQueryPrefix$t');
    return _searchByVector(vec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey, sw: sw);
  }

  /// 与某实体最相似的其它活跃实体（推荐）：用该实体首个 chunk 向量检索并排除自身。
  Future<List<SemanticHit>> findSimilarToEntity(
    String entityType,
    int entityId, {
    int limit = 3,
    double minScore = 0.5,
    Set<String>? entityTypes,
  }) async {
    final rows = await (db.select(db.embeddings)
          ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId))
          ..limit(1))
        .get();
    if (rows.isEmpty) return const [];
    final vec = f32FromBytes(rows.first.embedding);
    return _searchByVector(vec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: '$entityType:$entityId', sw: Stopwatch()..start());
  }

  Future<List<SemanticHit>> _searchByVector(
    List<double> qvec, {
    required int limit,
    required double minScore,
    Set<String>? entityTypes,
    String? excludeKey,
    Stopwatch? sw,
  }) async {
    final timer = sw ?? (Stopwatch()..start());
    if (await _ensureVectorReady()) {
      try {
        final hits = await _searchWithSqlVector(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);
        if (kDebugMode) debugPrint('[perf] semantic_search_ms=${timer.elapsedMilliseconds} backend=sqlite_vector hits=${hits.length}');
        return hits;
      } catch (e) {
        _vectorReady = false;
        if (kDebugMode) debugPrint('[perf] sqlite_vector scan failed, fallback to dart cosine: $e');
      }
    }
    final hits = await _searchWithDartFallback(
      qvec,
      limit: limit,
      minScore: minScore,
      entityTypes: entityTypes,
      excludeKey: excludeKey,
    );
    if (kDebugMode) debugPrint('[perf] semantic_search_ms=${timer.elapsedMilliseconds} backend=dart_cosine hits=${hits.length}');
    return hits;
  }

  /// Dart 余弦回退：SQL 侧完成软删/类型/排除过滤，向量扫描在阈值以上移入后台 isolate。
  Future<List<SemanticHit>> _searchWithDartFallback(
    List<double> qvec, {
    required int limit,
    required double minScore,
    Set<String>? entityTypes,
    String? excludeKey,
  }) async {
    final where = <String>[
      "((e.entity_type = 'transaction' AND EXISTS (SELECT 1 FROM transactions t WHERE t.id = e.entity_id AND t.deleted_at IS NULL)) OR (e.entity_type = 'todo' AND EXISTS (SELECT 1 FROM todos t WHERE t.id = e.entity_id AND t.deleted_at IS NULL)) OR (e.entity_type = 'journal' AND EXISTS (SELECT 1 FROM journals j WHERE j.id = e.entity_id AND j.deleted_at IS NULL)) OR (e.entity_type = 'diet' AND EXISTS (SELECT 1 FROM diet_logs d WHERE d.id = e.entity_id AND d.deleted_at IS NULL)) OR (e.entity_type = 'exercise' AND EXISTS (SELECT 1 FROM exercise_logs x WHERE x.id = e.entity_id AND x.deleted_at IS NULL)))",
    ];
    final vars = <Variable<Object>>[];
    if (entityTypes != null && entityTypes.isNotEmpty) {
      where.add('e.entity_type IN (${List.filled(entityTypes.length, '?').join(', ')})');
      for (final t in entityTypes) {
        vars.add(Variable<String>(t));
      }
    }
    if (excludeKey != null) {
      final parts = excludeKey.split(':');
      final exId = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (parts.length == 2 && exId != null) {
        where.add('NOT (e.entity_type = ? AND e.entity_id = ?)');
        vars.add(Variable<String>(parts[0]));
        vars.add(Variable<int>(exId));
      }
    }
    final sql = 'SELECT e.entity_type, e.entity_id, e.chunk_text, e.embedding FROM embeddings e WHERE ${where.join(' AND ')}';
    final rows = await db.customSelect(
      sql,
      variables: vars,
      readsFrom: {db.embeddings, db.transactions, db.todos, db.journals},
    ).get();
    if (rows.isEmpty) return const [];
    final keys = <String>[];
    final texts = <String>[];
    final vectors = <Uint8List>[];
    for (final r in rows) {
      final type = r.read<String>('entity_type');
      final id = r.read<int>('entity_id');
      keys.add('$type:$id');
      texts.add(r.read<String>('chunk_text'));
      vectors.add(r.read<Uint8List>('embedding'));
    }
    final rawHits = vectors.length < fallbackIsolateThreshold
        ? scanEmbeddingCandidates(qvec: qvec, vectors: vectors, keys: keys, texts: texts, limit: limit, minScore: minScore)
        : await Isolate.run(() => scanEmbeddingCandidates(qvec: qvec, vectors: vectors, keys: keys, texts: texts, limit: limit, minScore: minScore));
    final out = <SemanticHit>[];
    for (final item in rawHits) {
      final key = item[0] as String;
      final text = item[1] as String;
      final score = (item[2] as num).toDouble();
      final idx = key.indexOf(':');
      if (idx <= 0) continue;
      final type = key.substring(0, idx);
      final id = int.tryParse(key.substring(idx + 1));
      if (id == null) continue;
      out.add(SemanticHit(entityType: type, entityId: id, chunkText: text, score: score));
    }
    return out;
  }

  /// sqlite-vector 路径（SQL 过滤下推）：软删过滤 EXISTS、entityTypes IN、excludeKey 全部在 SQL 侧完成。
  Future<List<SemanticHit>> _searchWithSqlVector(
    List<double> qvec, {
    required int limit,
    required double minScore,
    Set<String>? entityTypes,
    String? excludeKey,
  }) async {
    final k = (limit * 6).clamp(40, 400);
    final where = <String>[
      "((e.entity_type = 'transaction' AND EXISTS (SELECT 1 FROM transactions t WHERE t.id = e.entity_id AND t.deleted_at IS NULL)) OR (e.entity_type = 'todo' AND EXISTS (SELECT 1 FROM todos t WHERE t.id = e.entity_id AND t.deleted_at IS NULL)) OR (e.entity_type = 'journal' AND EXISTS (SELECT 1 FROM journals j WHERE j.id = e.entity_id AND j.deleted_at IS NULL)) OR (e.entity_type = 'diet' AND EXISTS (SELECT 1 FROM diet_logs d WHERE d.id = e.entity_id AND d.deleted_at IS NULL)) OR (e.entity_type = 'exercise' AND EXISTS (SELECT 1 FROM exercise_logs x WHERE x.id = e.entity_id AND x.deleted_at IS NULL)))",
    ];
    final vars = <Variable<Object>>[Variable<Uint8List>(f32ToBytes(qvec))];
    if (entityTypes != null && entityTypes.isNotEmpty) {
      final placeholders = entityTypes.map((_) => '?').join(', ');
      where.add('e.entity_type IN ($placeholders)');
      for (final t in entityTypes) {
        vars.add(Variable<String>(t));
      }
    }
    if (excludeKey != null) {
      final parts = excludeKey.split(':');
      final exId = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (parts.length == 2 && exId != null) {
        where.add('NOT (e.entity_type = ? AND e.entity_id = ?)');
        vars.add(Variable<String>(parts[0]));
        vars.add(Variable<int>(exId));
      }
    }
    final sql = "SELECT e.entity_type, e.entity_id, e.chunk_text, v.distance AS distance FROM embeddings e JOIN vector_full_scan('embeddings', 'embedding', ?, $k) AS v ON e.rowid = v.rowid WHERE ${where.join(' AND ')} ORDER BY v.distance ASC LIMIT $k";
    final rows = await db.customSelect(sql, variables: vars, readsFrom: {db.embeddings, db.transactions, db.todos, db.journals}).get();
    final best = <String, SemanticHit>{};
    for (final r in rows) {
      final type = r.read<String>('entity_type');
      final id = r.read<int>('entity_id');
      final key = '$type:$id';
      final distance = (r.data['distance'] as num).toDouble();
      final score = 1.0 - distance;
      if (score < minScore) continue;
      final prev = best[key];
      if (prev == null || score > prev.score) {
        best[key] = SemanticHit(entityType: type, entityId: id, chunkText: r.read<String>('chunk_text'), score: score);
      }
    }
    final list = best.values.toList()..sort((a, b) => b.score.compareTo(a.score));
    return list.take(limit).toList();
  }

  static Uint8List f32ToBytes(List<double> v) {
    final data = ByteData(v.length * 4);
    for (var i = 0; i < v.length; i++) {
      data.setFloat32(i * 4, v[i], Endian.little);
    }
    return data.buffer.asUint8List();
  }

  static List<double> f32FromBytes(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final n = bytes.length ~/ 4;
    final out = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      out[i] = data.getFloat32(i * 4, Endian.little);
    }
    return out;
  }

  /// 余弦相似度（兼容未归一化向量）。
  static double cosine(List<double> a, List<double> b) {
    final n = a.length < b.length ? a.length : b.length;
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < n; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na <= 0 || nb <= 0) return 0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }
}

/// 纯函数：Dart 余弦回退扫描（可在后台 isolate 执行）。
/// 返回每个实体最高分 chunk，按分数降序，最多 [limit] 条；元素为 [key, chunkText, score]。
List<List<Object>> scanEmbeddingCandidates({
  required List<double> qvec,
  required List<Uint8List> vectors,
  required List<String> keys,
  required List<String> texts,
  required int limit,
  required double minScore,
}) {
  var qNormSq = 0.0;
  for (final q in qvec) {
    qNormSq += q * q;
  }
  final bestScore = <String, double>{};
  final bestText = <String, String>{};
  final bestOrder = <String, int>{};
  final order = <String>[];
  final n = vectors.length;
  for (var i = 0; i < n; i++) {
    final bytes = vectors[i];
    final bd = ByteData.sublistView(bytes);
    final dim = bytes.length ~/ 4;
    final m = dim < qvec.length ? dim : qvec.length;
    var dot = 0.0, nb = 0.0;
    for (var j = 0; j < m; j++) {
      final b = bd.getFloat32(j * 4, Endian.little);
      dot += qvec[j] * b;
      nb += b * b;
    }
    final score = (qNormSq <= 0 || nb <= 0) ? 0.0 : dot / (math.sqrt(qNormSq) * math.sqrt(nb));
    if (score < minScore) continue;
    final key = keys[i];
    final prev = bestScore[key];
    if (prev == null) {
      bestScore[key] = score;
      bestText[key] = texts[i];
      bestOrder[key] = order.length;
      order.add(key);
    } else if (score > prev) {
      bestScore[key] = score;
      bestText[key] = texts[i];
    }
  }
  order.sort((a, b) {
    final c = bestScore[b]!.compareTo(bestScore[a]!);
    if (c != 0) return c;
    return bestOrder[a]!.compareTo(bestOrder[b]!);
  });
  return [
    for (final k in order.take(limit)) <Object>[k, bestText[k]!, bestScore[k]!],
  ];
}

