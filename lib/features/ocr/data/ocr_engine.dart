import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:rusto_flutter/rusto_flutter.dart';

import 'ocr_result.dart';

/// 本地 OCR 引擎：rusto_flutter（Rust + MNN，纯离线）加载 PP-OCRv6 small int8 模型。
/// 模型资源：assets/models/ocr/small-int8（det.mnn 2.6MB + rec.mnn 14MB + dict.txt 75KB）；
/// 原生库 librusto.so（arm64-v8a）位于 android/app/src/main/jniLibs/。
/// 推理在后台 isolate 运行，避免阻塞 UI。
class OcrEngine {
  OcrEngine._();

  static final instance = OcrEngine._();

  static const _detAsset = 'assets/models/ocr/small-int8/det.mnn';
  static const _recAsset = 'assets/models/ocr/small-int8/rec.mnn';
  static const _dictAsset = 'assets/models/ocr/small-int8/dict.txt';

  Future<String>? _modelDirFuture;

  Future<String> _modelDir() {
    final cached = _modelDirFuture;
    if (cached != null) return cached;
    return _modelDirFuture = _extractModels();
  }

  Future<String> _extractModels() async {
    final dir = Directory('${Directory.systemTemp.path}/my_life_ocr_models');
    await dir.create(recursive: true);
    for (final entry in {
      _detAsset: 'det.mnn',
      _recAsset: 'rec.mnn',
      _dictAsset: 'dict.txt',
    }.entries) {
      final file = File('${dir.path}/${entry.value}');
      final bytes = await rootBundle.load(entry.key);
      if (file.existsSync() && file.lengthSync() == bytes.lengthInBytes) continue;
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    }
    return dir.path;
  }

  /// 识别一张图（本地）。失败返回 OcrResult.failed，不抛异常。
  Future<OcrResult> recognize(String imagePath, {String? modelDir, bool isolate = true}) async {
    final dir = modelDir ?? await _modelDir();
    final started = DateTime.now();
    try {
      final blocks = await (isolate
          ? Isolate.run(() => _runSync(imagePath, dir))
          : Future.value(_runSync(imagePath, dir)));
      final ordered = OcrResult.readingOrder(blocks);
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      if (kDebugMode) {
        debugPrint('[ocr] $elapsed ms · ${ordered.length} blocks · $imagePath');
      }
      return OcrResult(
        blocks: ordered,
        outcome: OcrResult.outcomeOf(ordered),
        elapsedMs: elapsed,
      );
    } catch (e) {
      return OcrResult.failed('$e');
    }
  }

  static List<OcrBlock> _runSync(String imagePath, String modelDir) {
    final engine = RustO.initialize(
      jsonEncode({
        'template': 'ppv6',
        'detection': {
          'modelPath': '$modelDir/det.mnn',
          'enabled': true,
        },
        'recognition': {
          'modelPath': '$modelDir/rec.mnn',
          'dictPath': '$modelDir/dict.txt',
          'enabled': true,
        },
      }),
    );
    try {
      final result = engine
          .detectTextBuilder()
          .image(imagePath)
          .withPostRecognition(scoreThreshold: 0.3)
          .asLines()
          .run();
      if (result is! DetectTextResultStructured) return const [];
      return [
        for (final line in result.results)
          if (line.text.trim().isNotEmpty)
            OcrBlock(
              text: line.text,
              confidence: line.score,
              left: line.frame.left.toDouble(),
              top: line.frame.top.toDouble(),
              right: line.frame.left.toDouble() + line.frame.width,
              bottom: line.frame.top.toDouble() + line.frame.height,
            ),
      ];
    } finally {
      engine.close();
    }
  }
}
