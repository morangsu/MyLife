import 'package:drift/drift.dart';

import '../../../core/database/database.dart';
import '../../../core/app_strings.dart';

class CategorySuggestion {
  final int categoryId;
  final String name;
  final double score;
  final String reason;
  const CategorySuggestion({required this.categoryId, required this.name, required this.score, required this.reason});
}

/// AI 分类建议（优化 9）：纯本地只读启发式（分类名匹配 → 历史相似备注 → 常用分类），只建议不写库。
/// 写入仍由用户确认（confirmWrites 二次确认）或用户在账目里手动修改，沿用现有审计。
class CategorySuggester {
  final AppDatabase db;
  CategorySuggester(this.db);

  static List<String> _tokens(String text) {
    final out = <String>{};
    var ascii = StringBuffer();
    var cjk = StringBuffer();
    void flushAscii() {
      if (ascii.length >= 2) out.add(ascii.toString());
      ascii = StringBuffer();
    }
    void flushCjk() {
      final s = cjk.toString();
      if (s.isEmpty) return;
      if (s.length == 1) out.add(s);
      for (var i = 0; i + 1 < s.length; i++) {
        out.add(s.substring(i, i + 2));
      }
      cjk = StringBuffer();
    }
    for (final r in text.toLowerCase().runes) {
      final isAsciiWord = (r >= 0x30 && r <= 0x39) || (r >= 0x61 && r <= 0x7A);
      final isCjk = (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF);
      if (isAsciiWord) {
        flushCjk();
        ascii.writeCharCode(r);
      } else if (isCjk) {
        flushAscii();
        cjk.writeCharCode(r);
      } else {
        flushAscii();
        flushCjk();
      }
    }
    flushAscii();
    flushCjk();
    return out.toList();
  }

  Future<CategorySuggestion?> suggest({required String note, String kind = 'expense'}) async {
    final cats = await db.select(db.categories).get();
    if (cats.isEmpty) return null;
    final byId = {for (final c in cats) c.id: c};
    final trimmed = note.trim();
    for (final c in cats) {
      final n = c.name.trim();
      if (n.isNotEmpty && trimmed.contains(n)) {
        return CategorySuggestion(categoryId: c.id, name: c.name, score: 1.0, reason: AppStrings.trData('分类名称匹配'));
      }
    }
    final tokens = _tokens(trimmed);
    final txns = await (db.select(db.transactions)
          ..where((t) => t.deletedAt.isNull() & t.kind.equals(kind) & t.categoryId.isNotNull()))
        .get();
    final catScores = <int, double>{};
    final catCount = <int, int>{};
    for (final t in txns) {
      final id = t.categoryId!;
      catCount[id] = (catCount[id] ?? 0) + 1;
      if (tokens.isEmpty) continue;
      final past = _tokens(t.note ?? '').toSet();
      if (past.isEmpty) continue;
      var overlap = 0;
      for (final tok in tokens) {
        if (past.contains(tok)) overlap++;
      }
      if (overlap > 0) {
        final sim = overlap / (tokens.length + past.length - overlap);
        catScores[id] = (catScores[id] ?? 0.0) + sim;
      }
    }
    if (catScores.isNotEmpty) {
      final bestId = catScores.keys.reduce((a, b) => catScores[a]! >= catScores[b]! ? a : b);
      final c = byId[bestId];
      if (c != null) {
        final raw = catScores[bestId]!;
        final score = (raw / (raw + 1)).clamp(0.3, 0.95).toDouble();
        return CategorySuggestion(categoryId: bestId, name: c.name, score: score, reason: AppStrings.trData('历史相似备注'));
      }
    }
    if (catCount.isNotEmpty) {
      final bestId = catCount.keys.reduce((a, b) => catCount[a]! >= catCount[b]! ? a : b);
      final c = byId[bestId];
      if (c != null) {
        final total = catCount.values.fold<int>(0, (a, b) => a + b);
        final score = (catCount[bestId]! / total).clamp(0.1, 0.9).toDouble();
        return CategorySuggestion(categoryId: bestId, name: c.name, score: score, reason: AppStrings.trData('常用分类'));
      }
    }
    return null;
  }
}
