/// 端侧文本向量化抽象：生产实现为 BGE（BgeEmbedder），测试用 Fake。
abstract class Embedder {
  int get dimension;
  String get modelVersion;
  Future<List<double>> embed(String text);
}

/// 语义检索命中（同一实体取最高分 chunk）。
class SemanticHit {
  final String entityType;
  final int entityId;
  final String chunkText;
  final double score;

  const SemanticHit({
    required this.entityType,
    required this.entityId,
    required this.chunkText,
    required this.score,
  });
}
