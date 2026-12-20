import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';

/// 日记草稿（本机 AppSettings 表 `journal_draft:<date>`，未保存内容自动保留）。
class JournalDraft {
  final String date;
  final String content;
  final List<String> tags;
  final String? mood;
  final int? energy;
  const JournalDraft({required this.date, required this.content, this.tags = const [], this.mood, this.energy});
}

/// 日记统计（优化 8）：篇数、字数、连续记录与本月篇数。
class JournalStats {
  final int total;
  final int totalWords;
  final int currentStreak;
  final int longestStreak;
  final int monthCount;
  const JournalStats({required this.total, required this.totalWords, required this.currentStreak, required this.longestStreak, required this.monthCount});
}

/// 日记数据层（§6.6 / §5.8）：一天一篇，local_date 唯一（软删兼容用部分唯一索引）。
class JournalRepository {
  final AppDatabase db;
  final Clock clock;
  final TagService tags;

  JournalRepository(this.db, this.clock, this.tags);

  /// 心情短码 → emoji（UI 也用它渲染）。
  static const Map<String, String> moodEmojis = {
    'happy': '😊',
    'calm': '😌',
    'tired': '😪',
    'sad': '😞',
    'excited': '🤩',
    'angry': '😤',
  };

  static void _checkMeta(String? mood, int? energy) {
    if (mood != null && !moodEmojis.containsKey(mood)) throw ArgumentError('未知心情: $mood');
    if (energy != null && (energy < 1 || energy > 5)) throw ArgumentError('精力需在 1–5 之间');
  }

  /// 字数：每个 CJK 汉字算 1，连续英文/数字算 1 个词，标点与空白不计。
  static int wordCount(String text) {
    var count = 0;
    var inWord = false;
    for (final r in text.runes) {
      final cjk = (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF);
      final wordChar = (r >= 0x30 && r <= 0x39) || (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A);
      if (cjk) {
        count++;
        inWord = false;
      } else if (wordChar) {
        if (!inWord) {
          count++;
          inWord = true;
        }
      } else {
        inWord = false;
      }
    }
    return count;
  }

  static DateTime _dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// 当前连续记录天数：今天已写从今天数，否则昨天已写从昨天数，否则 0。
  static int currentStreak(Set<String> dates, DateTime today) {
    var cursor = _dateOnly(today);
    if (!dates.contains(localDate(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!dates.contains(localDate(cursor))) return 0;
    }
    var count = 0;
    while (dates.contains(localDate(cursor))) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  /// 最长连续记录天数。
  static int longestStreak(Set<String> dates) {
    if (dates.isEmpty) return 0;
    final sorted = dates.map((s) => _dateOnly(parseLocalDate(s))).toList()..sort();
    var best = 1;
    var run = 1;
    for (var i = 1; i < sorted.length; i++) {
      final diff = sorted[i].difference(sorted[i - 1]).inDays;
      if (diff == 1) {
        run++;
        if (run > best) best = run;
      } else if (diff > 1) {
        run = 1;
      }
    }
    return best;
  }

  /// 语义索引入队回调。
  void Function(String entityType, int entityId)? onEmbeddingNeeded;

  Stream<List<Journal>> watchAll() {
    final q = db.select(db.journals)
      ..where((j) => j.deletedAt.isNull())
      ..orderBy([(j) => OrderingTerm.desc(j.localDate)]);
    return q.watch();
  }

  Future<Journal?> getByDate(String date) async {
    return (db.select(db.journals)
          ..where((j) => j.localDate.equals(date) & j.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Future<Journal?> getById(int id) async {
    return (db.select(db.journals)..where((j) => j.id.equals(id))).getSingleOrNull();
  }

  /// 保存某天的日记：活跃行存在则更新；否则若有同日期软删行则「复活」（清墓碑），否则新建。
  Future<int> saveForDate({
    required String date,
    required String content,
    List<String> tags = const [],
    String? mood,
    int? energy,
    String source = 'manual',
    bool aiGenerated = false,
  }) async {
    _checkMeta(mood, energy);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final savedId = await db.transaction(() async {
      final any = await (db.select(db.journals)..where((j) => j.localDate.equals(date))).get();
      final active = any.where((j) => j.deletedAt == null).firstOrNull;
      int id;
      if (active != null) {
        await (db.update(db.journals)..where((j) => j.id.equals(active.id))).write(JournalsCompanion(
          content: Value(content),
          tagsJson: Value(TagService.encode(tags)),
          mood: Value(mood),
          energy: Value(energy),
          updatedAt: Value(nowMs),
        ));
        id = active.id;
      } else if (any.isNotEmpty) {
        final tomb = any.first;
        await (db.update(db.journals)..where((j) => j.id.equals(tomb.id))).write(JournalsCompanion(
          content: Value(content),
          tagsJson: Value(TagService.encode(tags)),
          mood: Value(mood),
          energy: Value(energy),
          source: Value(source),
          aiGenerated: Value(aiGenerated),
          deletedAt: const Value(null),
          updatedAt: Value(nowMs),
        ));
        id = tomb.id;
      } else {
        id = await db.into(db.journals).insert(JournalsCompanion.insert(
              localDate: date,
              content: content,
              mood: Value(mood),
              energy: Value(energy),
              tagsJson: Value(TagService.encode(tags)),
              source: Value(source),
              aiGenerated: Value(aiGenerated),
              createdAt: nowMs,
              updatedAt: nowMs,
            ));
      }
      await this.tags.sync(tags);
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('journal', savedId));
    return savedId;
  }

  static const String _draftPrefix = 'journal_draft:';
  String _draftKey(String date) => '$_draftPrefix$date';

  /// 保存/覆盖草稿；内容、标签、心情、精力都为空则清除草稿。
  Future<void> saveDraft(String date, {required String content, List<String> tags = const [], String? mood, int? energy}) async {
    _checkMeta(mood, energy);
    if (content.trim().isEmpty && tags.isEmpty && mood == null && energy == null) {
      await clearDraft(date);
      return;
    }
    await db.into(db.appSettings).insertOnConflictUpdate(AppSettingsCompanion.insert(
          key: _draftKey(date),
          value: jsonEncode({'content': content, 'tags': tags, if (mood != null) 'mood': mood, if (energy != null) 'energy': energy}),
          updatedAt: clock.now().millisecondsSinceEpoch,
        ));
  }

  Future<JournalDraft?> getDraft(String date) async {
    final row = await (db.select(db.appSettings)..where((s) => s.key.equals(_draftKey(date)))).getSingleOrNull();
    if (row == null) return null;
    try {
      final m = jsonDecode(row.value);
      if (m is! Map) return null;
      final content = (m['content'] as String?) ?? '';
      final tags = ((m['tags'] as List?) ?? const []).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      final mood = m['mood'] is String ? m['mood'] as String : null;
      final energy = m['energy'] is int ? m['energy'] as int : null;
      if (content.trim().isEmpty && tags.isEmpty && mood == null && energy == null) return null;
      return JournalDraft(date: date, content: content, tags: tags, mood: mood, energy: energy);
    } catch (_) {
      return null;
    }
  }

  /// 那年今日：往年同月同日的活跃日记（按年份倒序，不含今年）。
  Future<List<Journal>> onThisDay(DateTime today) async {
    final suffix = '-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final todayStr = localDate(today);
    final rows = await (db.select(db.journals)
          ..where((j) => j.deletedAt.isNull() & j.localDate.like('%$suffix'))
          ..orderBy([(j) => OrderingTerm.desc(j.localDate)]))
        .get();
    return rows.where((j) => j.localDate.compareTo(todayStr) < 0).toList();
  }

  /// 日记统计（优化 8）：篇数/字数/连续记录/本月篇数。
  Future<JournalStats> stats(DateTime today) async {
    final rows = await (db.select(db.journals)..where((j) => j.deletedAt.isNull())).get();
    final dates = {for (final j in rows) j.localDate};
    final month = monthKey(today);
    return JournalStats(
      total: rows.length,
      totalWords: rows.fold<int>(0, (a, j) => a + wordCount(j.content)),
      currentStreak: currentStreak(dates, today),
      longestStreak: longestStreak(dates),
      monthCount: rows.where((j) => j.localDate.startsWith('$month-')).length,
    );
  }

  Future<void> clearDraft(String date) async {
    await (db.delete(db.appSettings)..where((s) => s.key.equals(_draftKey(date)))).go();
  }

  Future<void> softDelete(int id) async {
    await (db.update(db.journals)..where((j) => j.id.equals(id)))
        .write(JournalsCompanion(deletedAt: Value(clock.now().millisecondsSinceEpoch)));
  }

  Future<void> restore(int id) async {
    await (db.update(db.journals)..where((j) => j.id.equals(id)))
        .write(const JournalsCompanion(deletedAt: Value(null)));
  }
}
