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
part 'semantic_index_service_indexing.dart';
part 'semantic_index_service_search.dart';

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

  Future<String> _textFor(String entityType, int entityId) => SemanticIndexIndexing(this).textForImpl(entityType, entityId);
  Future<int> indexEntity(String entityType, int entityId) => SemanticIndexIndexing(this).indexEntityImpl(entityType, entityId);
  Future<int> reindexAll() => SemanticIndexIndexing(this).reindexAllImpl();
  Future<int> countEmbeddings() => SemanticIndexIndexing(this).countEmbeddingsImpl();
  Future<int> countIndexableEntities() => SemanticIndexIndexing(this).countIndexableEntitiesImpl();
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

  Future<List<SemanticHit>> _searchByVector(List<double> qvec, {required int limit, required double minScore, Set<String>? entityTypes, String? excludeKey, Stopwatch? sw}) => SemanticIndexSearch(this).searchByVectorImpl(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey, sw: sw);
  Future<List<SemanticHit>> _searchWithDartFallback(List<double> qvec, {required int limit, required double minScore, Set<String>? entityTypes, String? excludeKey}) => SemanticIndexSearch(this).searchWithDartFallbackImpl(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);
  Future<List<SemanticHit>> _searchWithSqlVector(List<double> qvec, {required int limit, required double minScore, Set<String>? entityTypes, String? excludeKey}) => SemanticIndexSearch(this).searchWithSqlVectorImpl(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);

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

