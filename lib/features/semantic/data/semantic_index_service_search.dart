part of 'semantic_index_service.dart';

/// 语义索引服务：向量检索（sqlite-vector / Dart 余弦回退，从主文件拆出）。
extension SemanticIndexSearch on SemanticIndexService {
  Future<List<SemanticHit>> searchByVectorImpl(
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
  Future<List<SemanticHit>> searchWithDartFallbackImpl(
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
  Future<List<SemanticHit>> searchWithSqlVectorImpl(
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
    final vars = <Variable<Object>>[Variable<Uint8List>(SemanticIndexService.f32ToBytes(qvec))];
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
}
