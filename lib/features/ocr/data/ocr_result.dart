/// OCR 识别结果（领域侧，不依赖具体引擎类型）。
class OcrBlock {
  const OcrBlock({
    required this.text,
    required this.confidence,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double confidence;
  final double left;
  final double top;
  final double right;
  final double bottom;

  static const double lowConfidenceThreshold = 0.80;

  bool get lowConfidence => confidence < lowConfidenceThreshold;
  double get centerY => (top + bottom) / 2;
}

enum OcrOutcome {
  success('识别成功'),
  partial('部分成功'),
  failed('识别失败'),
  noText('没有发现文字');

  const OcrOutcome(this.label);
  final String label;
}

class OcrResult {
  const OcrResult({
    required this.blocks,
    required this.outcome,
    this.error,
    this.elapsedMs = 0,
  });

  const OcrResult.failed(String this.error)
      : blocks = const [],
        outcome = OcrOutcome.failed,
        elapsedMs = 0;

  final List<OcrBlock> blocks;
  final OcrOutcome outcome;
  final String? error;
  final int elapsedMs;

  bool get isEmpty => blocks.isEmpty;
  bool get ok => outcome == OcrOutcome.success || outcome == OcrOutcome.partial;

  /// 所有识别行按阅读顺序拼接的纯文本。
  String get text => blocks.map((b) => b.text).join('\n');

  /// 按阅读顺序（行内从左到右、行间从上到下）排序。
  static List<OcrBlock> readingOrder(List<OcrBlock> raw) {
    if (raw.isEmpty) return const [];
    final sorted = [...raw]..sort((a, b) => a.centerY.compareTo(b.centerY));
    final lines = <List<OcrBlock>>[];
    for (final block in sorted) {
      final height = (block.bottom - block.top).abs().clamp(1.0, double.infinity);
      final last = lines.isEmpty ? null : lines.last;
      if (last != null) {
        final lastCenter = last.fold<double>(0, (sum, b) => sum + b.centerY) / last.length;
        if ((block.centerY - lastCenter).abs() < height * 0.6) {
          last.add(block);
          continue;
        }
      }
      lines.add([block]);
    }
    final out = <OcrBlock>[];
    for (final line in lines) {
      line.sort((a, b) => a.left.compareTo(b.left));
      out.addAll(line);
    }
    return out;
  }

  static OcrOutcome outcomeOf(List<OcrBlock> blocks) {
    if (blocks.isEmpty) return OcrOutcome.noText;
    if (blocks.every((b) => b.lowConfidence)) return OcrOutcome.partial;
    return OcrOutcome.success;
  }
}
