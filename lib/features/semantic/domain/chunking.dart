import 'dart:convert';

import 'package:crypto/crypto.dart';

/// BGE 查询侧中文指令前缀（§5.5）：仅 query 侧添加，passage 侧不加；换模型/换指令必须重建全部索引。
const String bgeQueryPrefix = '为这个句子生成表示以用于检索相关文章：';

class TextChunk {
  final String text;
  final String hash; // chunk_text 的 SHA-256
  const TextChunk(this.text, this.hash);
}

/// 文本切片（RFC-013）：空文本→空；<=maxChars→单片；超长按 maxChars 切，优先在断句/空白处断开；
/// 相同 hash 的重复 chunk 去重；chunk_hash 作为去重键（§5.5）。
List<TextChunk> chunkText(String text, {int maxChars = 200, int overlap = 0}) {
  if (maxChars <= 0) throw ArgumentError('maxChars 必须 > 0');
  if (overlap < 0 || overlap >= maxChars) throw ArgumentError('overlap 不合法');
  final normalized = text.trim();
  if (normalized.isEmpty) return const [];
  final runes = normalized.runes.toList();
  final out = <TextChunk>[];
  final seen = <String>{};
  var start = 0;
  while (start < runes.length) {
    var end = start + maxChars;
    if (end >= runes.length) {
      end = runes.length;
    } else {
      // 在最后 40 个字符内找断句/空白，避免把词句硬切开
      final lookback = end - 40 < start + 1 ? start + 1 : end - 40;
      var cut = -1;
      for (var i = end - 1; i >= lookback; i--) {
        final ch = String.fromCharCode(runes[i]);
        if ('。！？；.!?;\n'.contains(ch) || ch.trim().isEmpty) {
          cut = i + 1;
          break;
        }
      }
      if (cut > start) end = cut;
    }
    final piece = String.fromCharCodes(runes.sublist(start, end)).trim();
    if (piece.isNotEmpty) {
      final hash = sha256.convert(utf8.encode(piece)).toString();
      if (seen.add(hash)) out.add(TextChunk(piece, hash));
    }
    if (end >= runes.length) break;
    start = overlap > 0 ? (end - overlap < start + 1 ? start + 1 : end - overlap) : end;
  }
  return out;
}
