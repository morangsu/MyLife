import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../../health/domain/health_models.dart';
part 'timeline_repository_window.dart';


/// 时间轴单条记录（跨模块统一视图）。
class TimelineEntry {
  final String type;
  final int id;
  final String title;
  final String subtitle;
  final String date;
  final int? amountCents;
  final String? kind;
  final bool done;
  final List<String> tags;
  final String source;

  const TimelineEntry({
    required this.type,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.date,
    this.amountCents,
    this.kind,
    this.done = false,
    this.tags = const [],
    this.source = 'manual',
  });
}

/// 一页时间轴数据：按日期窗口加载；[nextBeforeDate] 是继续向更早加载时的排他上界。
class TimelinePageData {
  final List<TimelineEntry> entries;
  final bool hasMore;
  final String? nextBeforeDate;

  const TimelinePageData({
    required this.entries,
    required this.hasMore,
    this.nextBeforeDate,
  });
}

/// 时间轴数据层（Round 39）：
/// - 首屏只加载最近 [windowDays] 天 + 未来日期（未来待办等），避免全量拉取/排序；
/// - 首次窗口为空时自动回退到最近有数据的日期窗口；
/// - 更早记录按 30 天窗口向过去分页，跨模块空档自动跳到下一个有数据的日期；
/// - 标签集合由单独轻量查询覆盖全部活跃记录（不加载正文）。
class TimelineRepository {
  final AppDatabase db;
  final Clock clock;

  TimelineRepository(this.db, this.clock);

  static const int windowDays = 30;

  Future<TimelinePageData> loadInitial() async {
    final today = localDate(clock.now());
    final from = _shiftDate(today, -(windowDays - 1));
    var windowFrom = from;
    var entries = await _loadWindow(fromDate: from);
    if (entries.isEmpty) {
      final latest = await _maxActiveDate();
      if (latest == null) return const TimelinePageData(entries: [], hasMore: false);
      windowFrom = _shiftDate(latest, -(windowDays - 1));
      entries = await _loadWindow(fromDate: windowFrom, toDate: latest);
    }
    final hasMore = await _hasActiveBefore(windowFrom);
    return TimelinePageData(entries: entries, hasMore: hasMore, nextBeforeDate: hasMore ? windowFrom : null);
  }

  Future<TimelinePageData> loadOlder({required String beforeDate}) async {
    final latest = await _maxActiveDate(beforeDate: beforeDate);
    if (latest == null) return const TimelinePageData(entries: [], hasMore: false);
    final windowFrom = _shiftDate(latest, -(windowDays - 1));
    final entries = await _loadWindow(fromDate: windowFrom, toDate: latest);
    final hasMore = await _hasActiveBefore(windowFrom);
    return TimelinePageData(entries: entries, hasMore: hasMore, nextBeforeDate: hasMore ? windowFrom : null);
  }

  /// 全部活跃记录的标签（只读 tags_json 列，不加载其余字段/不排序）。
  Future<Set<String>> loadAllTags() async {
    final tx = db.selectOnly(db.transactions)
      ..addColumns([db.transactions.tagsJson])
      ..where(db.transactions.deletedAt.isNull());
    final td = db.selectOnly(db.todos)
      ..addColumns([db.todos.tagsJson])
      ..where(db.todos.deletedAt.isNull());
    final jn = db.selectOnly(db.journals)
      ..addColumns([db.journals.tagsJson])
      ..where(db.journals.deletedAt.isNull());
    final res = await Future.wait([tx.get(), td.get(), jn.get()]);
    final tags = <String>{};
    for (final r in res[0]) {
      tags.addAll(TagService.decode(r.read(db.transactions.tagsJson) ?? '[]'));
    }
    for (final r in res[1]) {
      tags.addAll(TagService.decode(r.read(db.todos.tagsJson) ?? '[]'));
    }
    for (final r in res[2]) {
      tags.addAll(TagService.decode(r.read(db.journals.tagsJson) ?? '[]'));
    }
    return tags;
  }

  Future<List<TimelineEntry>> _loadWindow({required String fromDate, String? toDate}) =>
      TimelineRepositoryWindow(this).loadWindowImpl(fromDate: fromDate, toDate: toDate);


  /// 所有活跃记录里的最大日期（YYYY-MM-DD）；[beforeDate] 非空时只找严格早于该日期的。
  Future<String?> _maxActiveDate({String? beforeDate}) async {
    final b = beforeDate;
    final txVars = <Variable<Object>>[if (b != null) Variable<String>(b)];
    final jnVars = <Variable<Object>>[if (b != null) Variable<String>(b)];
    final dietVars = <Variable<Object>>[if (b != null) Variable<String>(b)];
    final exVars = <Variable<Object>>[if (b != null) Variable<String>(b)];
    final boundaryMs = b == null ? null : _dateStartMs(b);
    final todoVars = <Variable<Object>>[if (boundaryMs != null) Variable<int>(boundaryMs)];
    final suffix = b == null ? '' : ' AND local_date < ?';
    final todoSuffix = boundaryMs == null ? '' : ' AND COALESCE(due_at, created_at) < ?';
    final res = await Future.wait([
      db.customSelect('SELECT MAX(local_date) AS d FROM transactions WHERE deleted_at IS NULL$suffix', variables: txVars, readsFrom: {db.transactions}).get(),
      db.customSelect('SELECT MAX(local_date) AS d FROM journals WHERE deleted_at IS NULL$suffix', variables: jnVars, readsFrom: {db.journals}).get(),
      db.customSelect('SELECT MAX(COALESCE(due_at, created_at)) AS ms FROM todos WHERE deleted_at IS NULL$todoSuffix', variables: todoVars, readsFrom: {db.todos}).get(),
      db.customSelect('SELECT MAX(local_date) AS d FROM diet_logs WHERE deleted_at IS NULL$suffix', variables: dietVars, readsFrom: {db.dietLogs}).get(),
      db.customSelect('SELECT MAX(local_date) AS d FROM exercise_logs WHERE deleted_at IS NULL$suffix', variables: exVars, readsFrom: {db.exerciseLogs}).get(),
    ]);
    String? best;
    void consider(String? d) {
      if (d != null && d.isNotEmpty && (best == null || d.compareTo(best!) > 0)) best = d;
    }
    consider(res[0].isEmpty ? null : res[0].first.data['d'] as String?);
    consider(res[1].isEmpty ? null : res[1].first.data['d'] as String?);
    final ms = res[2].isEmpty ? null : res[2].first.data['ms'] as int?;
    if (ms != null) consider(localDate(DateTime.fromMillisecondsSinceEpoch(ms)));
    consider(res[3].isEmpty ? null : res[3].first.data['d'] as String?);
    consider(res[4].isEmpty ? null : res[4].first.data['d'] as String?);
    return best;
  }

  Future<bool> _hasActiveBefore(String dateExclusive) async => (await _maxActiveDate(beforeDate: dateExclusive)) != null;

  static String _fmtNum(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  static String _shiftDate(String date, int days) {
    final p = date.split('-');
    return localDate(DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]) + days));
  }

  static int _dateStartMs(String date) {
    final p = date.split('-');
    return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2])).millisecondsSinceEpoch;
  }

  static String _kindLabel(String kind) {
    switch (kind) {
      case 'income':
        return '收入';
      case 'expense':
        return '支出';
      case 'transfer':
        return '转账';
      default:
        return kind;
    }
  }

  static String _sourceLabel(String source) {
    switch (source) {
      case 'ocr':
        return '拍照';
      case 'ai':
        return 'AI';
      case 'import':
        return '导入';
      default:
        return '手动';
    }
  }
}
