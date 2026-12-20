part of 'semantic_index_service.dart';

/// float32 向量编解码与余弦工具（从 semantic_index_service.dart 拆出的纯函数）。
Uint8List f32ToBytesImpl(List<double> v) {
  final data = ByteData(v.length * 4);
  for (var i = 0; i < v.length; i++) {
    data.setFloat32(i * 4, v[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

List<double> f32FromBytesImpl(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final n = bytes.length ~/ 4;
  final out = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    out[i] = data.getFloat32(i * 4, Endian.little);
  }
  return out;
}

/// 余弦相似度（兼容未归一化向量）。
double cosineImpl(List<double> a, List<double> b) {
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
