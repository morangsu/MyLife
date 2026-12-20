part of 'semantic_index_service.dart';

/// 语义索引服务：公共搜索入口与向量扩展初始化（从主文件拆出）。
extension SemanticIndexApi on SemanticIndexService {
  Future<bool> ensureVectorReadyImpl() async {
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

  Future<List<SemanticHit>> searchImpl(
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
  Future<List<SemanticHit>> findSimilarTextImpl(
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
  Future<List<SemanticHit>> findSimilarToEntityImpl(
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
    final vec = SemanticIndexService.f32FromBytes(rows.first.embedding);
    return _searchByVector(vec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: '$entityType:$entityId', sw: Stopwatch()..start());
  }
}
