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
part 'semantic_index_service_api.dart';
part 'semantic_index_service_math.dart';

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

  Future<String> _textFor(String entityType, int entityId) => SemanticIndexIndexing(this).textForImpl(entityType, entityId);
  Future<int> indexEntity(String entityType, int entityId) => SemanticIndexIndexing(this).indexEntityImpl(entityType, entityId);
  Future<int> reindexAll() => SemanticIndexIndexing(this).reindexAllImpl();
  Future<int> countEmbeddings() => SemanticIndexIndexing(this).countEmbeddingsImpl();
  Future<int> countIndexableEntities() => SemanticIndexIndexing(this).countIndexableEntitiesImpl();
  Future<bool> _ensureVectorReady() => SemanticIndexApi(this).ensureVectorReadyImpl();
  Future<List<SemanticHit>> search(String query, {int limit = 10, double minScore = 0.01, Set<String>? entityTypes, String? excludeKey}) => SemanticIndexApi(this).searchImpl(query, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);
  Future<List<SemanticHit>> findSimilarText(String text, {int limit = 5, double minScore = 0.5, Set<String>? entityTypes, String? excludeKey}) => SemanticIndexApi(this).findSimilarTextImpl(text, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);
  Future<List<SemanticHit>> findSimilarToEntity(String entityType, int entityId, {int limit = 3, double minScore = 0.5, Set<String>? entityTypes}) => SemanticIndexApi(this).findSimilarToEntityImpl(entityType, entityId, limit: limit, minScore: minScore, entityTypes: entityTypes);

  Future<List<SemanticHit>> _searchByVector(List<double> qvec, {required int limit, required double minScore, Set<String>? entityTypes, String? excludeKey, Stopwatch? sw}) => SemanticIndexSearch(this).searchByVectorImpl(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey, sw: sw);
  Future<List<SemanticHit>> _searchWithDartFallback(List<double> qvec, {required int limit, required double minScore, Set<String>? entityTypes, String? excludeKey}) => SemanticIndexSearch(this).searchWithDartFallbackImpl(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);
  Future<List<SemanticHit>> _searchWithSqlVector(List<double> qvec, {required int limit, required double minScore, Set<String>? entityTypes, String? excludeKey}) => SemanticIndexSearch(this).searchWithSqlVectorImpl(qvec, limit: limit, minScore: minScore, entityTypes: entityTypes, excludeKey: excludeKey);

  static Uint8List f32ToBytes(List<double> v) => f32ToBytesImpl(v);

  static List<double> f32FromBytes(Uint8List bytes) => f32FromBytesImpl(bytes);

  /// 余弦相似度（兼容未归一化向量）。
  static double cosine(List<double> a, List<double> b) => cosineImpl(a, b);
}

