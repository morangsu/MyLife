import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';

/// 待办数据层（§6.5 + 优化 4）：基础清单 + 截止日 + 到期提醒 + 重复规则（完成生成下一次）+ 子任务。
/// 改 due_at 重置 reminded=NULL。
class TodoRepository {
  final AppDatabase db;
  final Clock clock;
  final TagService tags;

  TodoRepository(this.db, this.clock, this.tags);

  static const List<String> repeatRules = ['daily', 'weekly', 'monthly', 'yearly'];

  static void _checkRepeat(String? rule) {
    if (rule != null && !repeatRules.contains(rule)) throw ArgumentError('未知重复规则: \$rule');
  }

  /// 下一次重复日期：daily +1 天；weekly +7 天；monthly/yearly 用 nextBilling 的月末 clamp。
  static DateTime nextOccurrence(DateTime anchor, String rule) {
    switch (rule) {
      case 'daily':
        return DateTime(anchor.year, anchor.month, anchor.day + 1, anchor.hour, anchor.minute);
      case 'weekly':
        return nextBilling(anchor, 'weekly');
      case 'monthly':
        return nextBilling(anchor, 'monthly');
      case 'yearly':
        return nextBilling(anchor, 'yearly');
      default:
        throw ArgumentError('未知重复规则: \$rule');
    }
  }

  /// 语义索引入队回调。
  void Function(String entityType, int entityId)? onEmbeddingNeeded;

  Stream<List<Todo>> watchAll() {
    final q = db.select(db.todos)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    return q.watch();
  }

  Stream<List<Todo>> watchDeleted() {
    final q = db.select(db.todos)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([(t) => OrderingTerm.desc(t.deletedAt)]);
    return q.watch();
  }

  Future<int> create({
    required String title,
    DateTime? dueAt,
    List<String> tags = const [],
    String? note,
    String? repeatRule,
  }) async {
    final t = title.trim();
    if (t.isEmpty) throw ArgumentError('标题不能为空');
    _checkRepeat(repeatRule);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final createdId = await db.transaction(() async {
      final id = await db.into(db.todos).insert(TodosCompanion.insert(
            title: t,
            dueAt: Value(dueAt?.millisecondsSinceEpoch),
            tagsJson: Value(TagService.encode(tags)),
            note: Value(note),
            repeatRule: Value(repeatRule),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await this.tags.sync(tags);
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('todo', createdId));
    return createdId;
  }

  /// 编辑：改 due_at 时同事务 reminded=NULL 并重排通知（§6.5）。
  Future<void> update({
    required int id,
    String? title,
    DateTime? dueAt,
    bool clearDue = false,
    List<String>? tags,
    String? note,
    String? repeatRule,
    bool clearRepeat = false,
  }) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    _checkRepeat(repeatRule);
    await db.transaction(() async {
      final before = await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (before == null || before.deletedAt != null) throw StateError('待办不存在');
      if (title != null && title.trim().isEmpty) throw ArgumentError('标题不能为空');
      final dueChanged = clearDue || (dueAt != null && dueAt.millisecondsSinceEpoch != before.dueAt);
      await (db.update(db.todos)..where((t) => t.id.equals(id))).write(TodosCompanion(
            title: title != null ? Value(title.trim()) : const Value.absent(),
            dueAt: clearDue ? const Value(null) : (dueAt != null ? Value(dueAt.millisecondsSinceEpoch) : const Value.absent()),
            reminded: dueChanged ? const Value(null) : const Value.absent(),
            tagsJson: tags != null ? Value(TagService.encode(tags)) : const Value.absent(),
            note: note != null ? Value(note) : const Value.absent(),
            repeatRule: clearRepeat ? const Value(null) : (repeatRule != null ? Value(repeatRule) : const Value.absent()),
            updatedAt: Value(nowMs),
          ));
      if (tags != null) await this.tags.sync(tags);
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('todo', id));
  }

  /// 完成/取消完成；完成带重复规则的待办时同事务生成下一次待办（保留标题/标签/备注/规则，reminded 重置）。
  Future<int?> toggleDone(int id, bool done) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    int? nextId;
    await db.transaction(() async {
      final before = await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (before == null || before.deletedAt != null) throw StateError('待办不存在');
      if (before.done == done) return;
      await (db.update(db.todos)..where((t) => t.id.equals(id))).write(TodosCompanion(
        done: Value(done),
        updatedAt: Value(nowMs),
      ));
      final rule = before.repeatRule;
      if (done && rule != null) {
        final anchor = before.dueAt != null ? DateTime.fromMillisecondsSinceEpoch(before.dueAt!) : clock.now();
        final next = nextOccurrence(anchor, rule);
        nextId = await db.into(db.todos).insert(TodosCompanion.insert(
              title: before.title,
              dueAt: Value(next.millisecondsSinceEpoch),
              tagsJson: Value(before.tagsJson),
              note: Value(before.note),
              repeatRule: Value(rule),
              createdAt: nowMs,
              updatedAt: nowMs,
            ));
      }
    });
    if (nextId != null) scheduleMicrotask(() => onEmbeddingNeeded?.call('todo', nextId!));
    return nextId;
  }

  // ---- 子任务（优化 4） ----

  Stream<List<TodoSubtask>> watchSubtasks(int todoId) {
    final q = db.select(db.todoSubtasks)
      ..where((s) => s.todoId.equals(todoId) & s.deletedAt.isNull())
      ..orderBy([(s) => OrderingTerm.asc(s.sortOrder), (s) => OrderingTerm.asc(s.id)]);
    return q.watch();
  }

  Stream<List<TodoSubtask>> watchAllSubtasks() {
    final q = db.select(db.todoSubtasks)
      ..where((s) => s.deletedAt.isNull())
      ..orderBy([(s) => OrderingTerm.asc(s.sortOrder), (s) => OrderingTerm.asc(s.id)]);
    return q.watch();
  }

  Future<List<TodoSubtask>> subtasksFor(int todoId) async {
    return (db.select(db.todoSubtasks)
          ..where((s) => s.todoId.equals(todoId) & s.deletedAt.isNull())
          ..orderBy([(s) => OrderingTerm.asc(s.sortOrder), (s) => OrderingTerm.asc(s.id)]))
        .get();
  }

  Future<int> addSubtask(int todoId, String title) async {
    final t = title.trim();
    if (t.isEmpty) throw ArgumentError('子任务标题不能为空');
    final parent = await (db.select(db.todos)..where((x) => x.id.equals(todoId))).getSingleOrNull();
    if (parent == null || parent.deletedAt != null) throw StateError('待办不存在');
    final nowMs = clock.now().millisecondsSinceEpoch;
    final existing = await subtasksFor(todoId);
    final order = existing.isEmpty ? 0 : existing.last.sortOrder + 1;
    return db.into(db.todoSubtasks).insert(TodoSubtasksCompanion.insert(
          todoId: todoId,
          title: t,
          sortOrder: Value(order),
          createdAt: nowMs,
          updatedAt: nowMs,
        ));
  }

  Future<void> updateSubtask(int id, {String? title, bool? done}) async {
    if (title != null && title.trim().isEmpty) throw ArgumentError('子任务标题不能为空');
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.todoSubtasks)..where((s) => s.id.equals(id) & s.deletedAt.isNull())).write(TodoSubtasksCompanion(
      title: title != null ? Value(title.trim()) : const Value.absent(),
      done: done != null ? Value(done) : const Value.absent(),
      updatedAt: Value(nowMs),
    ));
  }

  Future<void> toggleSubtask(int id, bool done) => updateSubtask(id, done: done);

  Future<void> deleteSubtask(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.todoSubtasks)..where((s) => s.id.equals(id))).write(TodoSubtasksCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
  }

  /// 归档 = 软删除进回收站（§5.8）。
  Future<void> archive(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.todos)..where((t) => t.id.equals(id)))
        .write(TodosCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)));
  }

  Future<void> restore(int id) async {
    await (db.update(db.todos)..where((t) => t.id.equals(id)))
        .write(const TodosCompanion(deletedAt: Value(null)));
  }
}
