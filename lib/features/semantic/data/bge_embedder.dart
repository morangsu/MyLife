import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import '../domain/embedder.dart';
import 'bge_tokenizer.dart';

/// 本地文本向量化（BGE-small-zh-v1.5 int8 ONNX，512 维）。
/// 池化：mean pooling + L2 归一（BGE 句向量定义）；模型内置 assets/models（~24MB）。
class BgeEmbedder implements Embedder {
  BgeEmbedder._(this._session, this._tokenizer);

  static const String modelAsset = 'assets/models/bge-small-zh-int8.onnx';
  static const String tokenizerAsset = 'assets/models/bge-tokenizer.json';
  static const String version = 'bge-small-zh-v1.5-int8';

  final OrtSession _session;
  final BgeTokenizer _tokenizer;

  static Future<BgeEmbedder>? _instance;

  @override
  int get dimension => bgeDimension;

  @override
  String get modelVersion => version;

  /// 进程内单例：缓存 Future 避免并发重复加载 24MB 模型；失败不永久缓存。
  static Future<BgeEmbedder> instance() {
    final cached = _instance;
    if (cached != null) return cached;
    final future = _load();
    _instance = future;
    future.then<void>((_) {}, onError: (Object e) {
      if (identical(_instance, future)) _instance = null;
    });
    return future;
  }

  static Future<BgeEmbedder> _load() async {
    final sw = Stopwatch()..start();
    final ort = OnnxRuntime();
    final session = await ort.createSessionFromAsset(modelAsset);
    final raw = await rootBundle.loadString(tokenizerAsset);
    final tokenizer = BgeTokenizer(BgeVocabulary.fromJsonString(raw));
    if (kDebugMode) debugPrint('[perf] bge_model_load_ms=${sw.elapsedMilliseconds}');
    return BgeEmbedder._(session, tokenizer);
  }

  @override
  Future<List<double>> embed(String text) async {
    final sw = Stopwatch()..start();
    final encoded = _tokenizer.encode(text);
    final ids = encoded.ids;
    final mask = encoded.attentionMask;
    final len = ids.length;
    final inputs = {
      'input_ids': await OrtValue.fromList(Int64List.fromList(ids), [1, len]),
      'attention_mask': await OrtValue.fromList(Int64List.fromList(mask), [1, len]),
      'token_type_ids': await OrtValue.fromList(Int64List(len), [1, len]),
    };
    final outputs = await _session.run(inputs);
    final first = outputs.values.first;
    final data = await first.asList();

    final flat = _flatten(data);
    final hidden = dimension;
    final pooled = Float64List(hidden);
    var counted = 0;
    for (var t = 0; t < len; t++) {
      if (mask[t] == 0) continue;
      counted++;
      final base = t * hidden;
      for (var d = 0; d < hidden; d++) {
        pooled[d] += flat[base + d];
      }
    }
    if (counted > 0) {
      for (var d = 0; d < hidden; d++) {
        pooled[d] /= counted;
      }
    }
    final out = l2Normalize(pooled);
    if (kDebugMode) debugPrint('[perf] bge_embed_ms=${sw.elapsedMilliseconds} tokens=$len');
    return out;
  }

  static List<double> _flatten(Object? data) {
    final out = <double>[];
    void walk(Object? node) {
      if (node is num) {
        out.add(node.toDouble());
      } else if (node is List) {
        for (final item in node) {
          walk(item);
        }
      }
    }

    walk(data);
    return out;
  }
}

/// L2 归一化为单位向量（余弦相似度即点积）。
List<double> l2Normalize(Float64List v) {
  var sum = 0.0;
  for (final x in v) {
    sum += x * x;
  }
  final norm = math.sqrt(sum);
  final out = <double>[];
  if (norm <= 0) return List<double>.filled(v.length, 0);
  for (var i = 0; i < v.length; i++) {
    out.add(v[i] / norm);
  }
  return out;
}

/// 延迟加载的 BGE Embedder：只在首次真正需要向量化时加载 24MB 模型（首屏不阻塞）。
class LazyBgeEmbedder implements Embedder {
  @override
  int get dimension => bgeDimension;

  @override
  String get modelVersion => BgeEmbedder.version;

  @override
  Future<List<double>> embed(String text) async {
    final sw = Stopwatch()..start();
    final real = await BgeEmbedder.instance();
    final out = await real.embed(text);
    if (kDebugMode) debugPrint('[perf] bge_embed_total_ms=${sw.elapsedMilliseconds} chars=${text.length}');
    return out;
  }
}
