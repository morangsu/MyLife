import 'dart:convert';

const int bgeDimension = 512;
const int bgeMaxTokens = 512;

class EncodedText {
  final List<int> ids;
  const EncodedText(this.ids);

  List<int> get attentionMask => List<int>.filled(ids.length, 1);
}

/// BGE 词表（BERT WordPiece 标准结构：model.vocab）。
class BgeVocabulary {
  final Map<String, int> vocab;
  final int unk;
  final int cls;
  final int sep;

  BgeVocabulary._(this.vocab, this.unk, this.cls, this.sep);

  factory BgeVocabulary.fromJson(Map<String, dynamic> json) {
    final model = (json['model'] as Map).cast<String, dynamic>();
    final raw = (model['vocab'] as Map).cast<String, dynamic>();
    final vocab = <String, int>{};
    raw.forEach((k, v) => vocab[k] = (v as num).toInt());
    return BgeVocabulary._(vocab, vocab['[UNK]'] ?? 100, vocab['[CLS]'] ?? 101, vocab['[SEP]'] ?? 102);
  }

  factory BgeVocabulary.fromJsonString(String raw) =>
      BgeVocabulary.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
}

/// 最小可用的 WordPiece 编码器（BGE 需要的部分）：[CLS] + pieces + [SEP]，最大 512。
class BgeTokenizer {
  final BgeVocabulary vocabulary;
  BgeTokenizer(this.vocabulary);

  EncodedText encode(String text) {
    final ids = <int>[vocabulary.cls];
    for (final piece in _split(text)) {
      for (final id in _wordPiece(piece)) {
        if (ids.length >= bgeMaxTokens - 1) break;
        ids.add(id);
      }
      if (ids.length >= bgeMaxTokens - 1) break;
    }
    ids.add(vocabulary.sep);
    return EncodedText(ids);
  }

  Iterable<String> _split(String text) sync* {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (_isCjk(rune) || _isPunct(ch) || ch.trim().isEmpty) {
        final pending = buffer.toString();
        if (pending.isNotEmpty) {
          yield pending;
          buffer.clear();
        }
        if (ch.trim().isNotEmpty) yield ch;
      } else {
        buffer.write(ch);
      }
    }
    final tail = buffer.toString();
    if (tail.isNotEmpty) yield tail;
  }

  static bool _isCjk(int rune) =>
      (rune >= 0x4E00 && rune <= 0x9FFF) ||
      (rune >= 0x3040 && rune <= 0x30FF) ||
      (rune >= 0xAC00 && rune <= 0xD7AF);

  static bool _isPunct(String ch) =>
      RegExp(r'[!-/:-@\[\]-\x60{-~。，、；：？！（）《》「」『』]').hasMatch(ch);

  Iterable<int> _wordPiece(String word) sync* {
    final lower = word.toLowerCase();
    if (lower.isEmpty) return;
    final direct = vocabulary.vocab[lower];
    if (direct != null) {
      yield direct;
      return;
    }
    var start = 0;
    final pieces = <int>[];
    while (start < lower.length) {
      var end = lower.length;
      var found = -1;
      while (start < end) {
        var piece = lower.substring(start, end);
        if (start > 0) piece = '##$piece';
        final id = vocabulary.vocab[piece];
        if (id != null) {
          found = id;
          break;
        }
        end--;
      }
      if (found < 0) {
        yield vocabulary.unk;
        return;
      }
      pieces.add(found);
      start = end;
    }
    yield* pieces;
  }
}
