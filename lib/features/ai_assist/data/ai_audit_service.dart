import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../journal/data/journal_repository.dart';
import '../../ledger/data/ledger_repository.dart';
import '../../todo/data/todo_repository.dart';

/// 回滚结果：rolled_back / partial / conflict / not_found / forbidden。
class RollbackOutcome {
  final String status;
  final String message;
  final List<String> restorableFields;
  final List<String> appliedFields;

  const RollbackOutcome({
    required this.status,
    required this.message,
    this.restorableFields = const [],
    this.appliedFields = const [],
  });

  bool get ok => status == 'rolled_back' || status == 'partial';
}

/// AI 审计与回滚（§4.4 / RFC-020）：
/// - 按来源 / 实体筛选审计记录
/// - 回滚 AI create：由用户触发软删除（或预算物理删）；不算 AI delete
/// - 回滚 AI update：恢复前先比对当前 updated_at（version）；不一致则仅允许“部分回滚”未被后续修改的字段
class AiAuditService {
  final AppDatabase db;
  final Clock clock;
  final LedgerRepository ledger;
  final TodoRepository todo;
  final JournalRepository journal;

  AiAuditService({
    required this.db,
    required this.clock,
    required this.ledger,
    required this.todo,
    required this.journal,
  });

  Future<List<AiAuditLog>> listAudits({String? entityType, String? action, int limit = 100}) {
    final q = db.select(db.aiAuditLogs);
    if (entityType != null) q.where((a) => a.entityType.equals(entityType));
    if (action != null) q.where((a) => a.action.equals(action));
    q.orderBy([(a) => OrderingTerm.desc(a.createdAt), (a) => OrderingTerm.desc(a.id)]);
    q.limit(limit);
    return q.get();
  }

  /// 回滚一条 AI 写入的审计记录。
  /// [fields] 为 null：无冲突时完整回滚，有冲突时返回 conflict + 可恢复字段清单；
  /// [fields] 非空：仅应用这些字段中仍可恢复的部分（部分回滚）。
  Future<RollbackOutcome> rollback(int auditId, {List<String>? fields}) async {
    final row = await (db.select(db.aiAuditLogs)..where((a) => a.id.equals(auditId))).getSingleOrNull();
    if (row == null) return const RollbackOutcome(status: 'not_found', message: '审计记录不存在');
    if (row.actor != 'ai') {
      return const RollbackOutcome(status: 'forbidden', message: '只能回滚 AI 写入的审计记录');
    }
    final nowMs = clock.now().millisecondsSinceEpoch;
    try {
      if (row.action == 'create') return await _rollbackCreate(row, nowMs);
      return await _rollbackUpdate(row, fields, nowMs);
    } catch (e) {
      return RollbackOutcome(status: 'conflict', message: '回滚失败：$e');
    }
  }

  Future<RollbackOutcome> _rollbackCreate(AiAuditLog audit, int nowMs) async {
    switch (audit.entityType) {
      case 'transaction':
        await ledger.softDeleteTransaction(audit.entityId);
        return const RollbackOutcome(status: 'rolled_back', message: '已撤销 AI 创建的流水（进入回收站）');
      case 'journal':
        await journal.softDelete(audit.entityId);
        return const RollbackOutcome(status: 'rolled_back', message: '已撤销 AI 创建的日记（进入回收站）');
      case 'todo':
        await todo.archive(audit.entityId);
        return const RollbackOutcome(status: 'rolled_back', message: '已撤销 AI 创建的待办（进入回收站）');
      case 'budget':
        await ledger.deleteBudget(audit.entityId);
        return const RollbackOutcome(status: 'rolled_back', message: '已撤销 AI 创建的预算');
      case 'diet':
        await (db.update(db.dietLogs)..where((d) => d.id.equals(audit.entityId))).write(
          DietLogsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)),
        );
        return const RollbackOutcome(status: 'rolled_back', message: '已撤销 AI 创建的饮食记录（进入回收站）');
      case 'exercise':
        await (db.update(db.exerciseLogs)..where((e) => e.id.equals(audit.entityId))).write(
          ExerciseLogsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)),
        );
        return const RollbackOutcome(status: 'rolled_back', message: '已撤销 AI 创建的运动记录（进入回收站）');
      default:
        return RollbackOutcome(status: 'conflict', message: '该实体类型暂不支持回滚：${audit.entityType}');
    }
  }

  Future<RollbackOutcome> _rollbackUpdate(AiAuditLog audit, List<String>? fields, int nowMs) async {
    final before = audit.beforeJson != null
        ? (jsonDecode(audit.beforeJson!) as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    final after = audit.afterJson != null
        ? (jsonDecode(audit.afterJson!) as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    switch (audit.entityType) {
      case 'transaction':
        return _rollbackTransactionUpdate(audit, before, after, fields, nowMs);
      case 'todo':
        return _rollbackTodoUpdate(audit, before, after, fields, nowMs);
      case 'journal':
        return _rollbackJournalUpdate(audit, before, after, fields, nowMs);
      case 'budget':
        return _rollbackBudgetUpdate(audit, before, after, fields, nowMs);
      default:
        return RollbackOutcome(status: 'conflict', message: '该实体类型暂不支持回滚：${audit.entityType}');
    }
  }

  Future<RollbackOutcome> _rollbackTransactionUpdate(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final txn = await ledger.getById(audit.entityId);
    if (txn == null || txn.deletedAt != null) {
      return const RollbackOutcome(status: 'conflict', message: '流水不存在或已删除');
    }
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterAmount = (after['amount_cents'] as num?)?.toInt();
    final beforeAmount = (before['amount_cents'] as num?)?.toInt();
    if (beforeAmount == null || afterAmount == null) {
      return const RollbackOutcome(status: 'conflict', message: '审计记录缺少金额快照');
    }
    final unchanged = afterUpdated != null && txn.updatedAt == afterUpdated && txn.amountCents == afterAmount;
    final restorable = <String>[];
    if (txn.amountCents == afterAmount) restorable.add('amount_cents');
    if (fields == null) {
      if (!unchanged) {
        return RollbackOutcome(
          status: 'conflict',
          message: '该内容在 AI 写入后已被修改，可选部分回滚或放弃',
          restorableFields: restorable,
        );
      }
      await db.transaction(() async {
        await (db.update(db.transactions)..where((t) => t.id.equals(txn.id)))
            .write(TransactionsCompanion(amountCents: Value(beforeAmount), updatedAt: Value(nowMs)));
        await ledger.checkBudgetAlerts(txn.localDate.substring(0, 7));
      });
      return const RollbackOutcome(status: 'rolled_back', message: '已回滚 AI 修改的金额', appliedFields: ['amount_cents']);
    }
    final wanted = fields.where((f) => f == 'amount_cents' && restorable.contains(f)).toList();
    if (wanted.isEmpty) {
      return RollbackOutcome(
        status: 'conflict',
        message: '所选字段已被后续修改，无法回滚',
        restorableFields: restorable,
      );
    }
    await db.transaction(() async {
      await (db.update(db.transactions)..where((t) => t.id.equals(txn.id)))
          .write(TransactionsCompanion(amountCents: Value(beforeAmount), updatedAt: Value(nowMs)));
      await ledger.checkBudgetAlerts(txn.localDate.substring(0, 7));
    });
    return RollbackOutcome(
      status: fields.length > wanted.length ? 'partial' : 'rolled_back',
      message: '已部分回滚：amount_cents',
      appliedFields: wanted,
      restorableFields: restorable,
    );
  }

  Future<RollbackOutcome> _rollbackTodoUpdate(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final row = await (db.select(db.todos)..where((t) => t.id.equals(audit.entityId))).getSingleOrNull();
    if (row == null || row.deletedAt != null) {
      return const RollbackOutcome(status: 'conflict', message: '待办不存在或已删除');
    }
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterTitle = after['title'] as String?;
    final afterDue = (after['due_at'] as num?)?.toInt();
    final afterTags = after['tags_json'] as String?;
    final afterNote = after['note'] as String?;
    final sameTitle = row.title == afterTitle;
    final sameDue = row.dueAt == afterDue;
    final sameTags = row.tagsJson == afterTags;
    final sameNote = row.note == afterNote;
    final unchanged = afterUpdated != null &&
        row.updatedAt == afterUpdated &&
        sameTitle &&
        sameDue &&
        sameTags &&
        sameNote;
    final restorable = <String>[];
    if (sameTitle && before['title'] != afterTitle) restorable.add('title');
    if (sameDue && before['due_at'] != afterDue) restorable.add('due_at');
    if (sameTags && before['tags_json'] != afterTags) restorable.add('tags_json');
    if (sameNote && before['note'] != afterNote) restorable.add('note');
    if (restorable.isEmpty) {
      return const RollbackOutcome(status: 'conflict', message: '没有可回滚的字段（均已被后续修改）');
    }
    List<String> toApply;
    if (fields == null) {
      if (!unchanged) {
        return RollbackOutcome(
          status: 'conflict',
          message: '该内容在 AI 写入后已被修改，可选部分回滚或放弃',
          restorableFields: restorable,
        );
      }
      toApply = restorable;
    } else {
      toApply = fields.where(restorable.contains).toList();
      if (toApply.isEmpty) {
        return RollbackOutcome(status: 'conflict', message: '所选字段已被后续修改，无法回滚', restorableFields: restorable);
      }
    }
    final newDue = toApply.contains('due_at') ? (before['due_at'] as num?)?.toInt() : row.dueAt;
    final dueChanged = newDue != row.dueAt;
    await db.transaction(() async {
      await (db.update(db.todos)..where((t) => t.id.equals(row.id))).write(TodosCompanion(
        title: toApply.contains('title') ? Value((before['title'] as String?) ?? row.title) : const Value.absent(),
        dueAt: toApply.contains('due_at') ? Value(newDue) : const Value.absent(),
        reminded: dueChanged ? const Value(null) : const Value.absent(),
        tagsJson: toApply.contains('tags_json') ? Value((before['tags_json'] as String?) ?? row.tagsJson) : const Value.absent(),
        note: toApply.contains('note') ? Value(before['note'] as String?) : const Value.absent(),
        updatedAt: Value(nowMs),
      ));
    });
    return RollbackOutcome(
      status: fields != null && fields.length > toApply.length ? 'partial' : 'rolled_back',
      message: '已回滚字段：${toApply.join(', ')}',
      appliedFields: toApply,
      restorableFields: restorable,
    );
  }

  Future<RollbackOutcome> _rollbackJournalUpdate(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final row = await (db.select(db.journals)..where((j) => j.id.equals(audit.entityId))).getSingleOrNull();
    if (row == null || row.deletedAt != null) {
      return const RollbackOutcome(status: 'conflict', message: '日记不存在或已删除');
    }
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterContent = after['content'] as String?;
    final afterTags = after['tags_json'] as String?;
    final sameContent = row.content == afterContent;
    final sameTags = row.tagsJson == afterTags;
    final unchanged = afterUpdated != null && row.updatedAt == afterUpdated && sameContent && sameTags;
    final restorable = <String>[];
    if (sameContent && before['content'] != afterContent) restorable.add('content');
    if (sameTags && before['tags_json'] != afterTags) restorable.add('tags_json');
    if (restorable.isEmpty) {
      return const RollbackOutcome(status: 'conflict', message: '没有可回滚的字段（均已被后续修改）');
    }
    List<String> toApply;
    if (fields == null) {
      if (!unchanged) {
        return RollbackOutcome(
          status: 'conflict',
          message: '该内容在 AI 写入后已被修改，可选部分回滚或放弃',
          restorableFields: restorable,
        );
      }
      toApply = restorable;
    } else {
      toApply = fields.where(restorable.contains).toList();
      if (toApply.isEmpty) {
        return RollbackOutcome(status: 'conflict', message: '所选字段已被后续修改，无法回滚', restorableFields: restorable);
      }
    }
    await (db.update(db.journals)..where((j) => j.id.equals(row.id))).write(JournalsCompanion(
      content: toApply.contains('content') ? Value((before['content'] as String?) ?? row.content) : const Value.absent(),
      tagsJson: toApply.contains('tags_json') ? Value((before['tags_json'] as String?) ?? row.tagsJson) : const Value.absent(),
      updatedAt: Value(nowMs),
    ));
    return RollbackOutcome(
      status: fields != null && fields.length > toApply.length ? 'partial' : 'rolled_back',
      message: '已回滚字段：${toApply.join(', ')}',
      appliedFields: toApply,
      restorableFields: restorable,
    );
  }

  Future<RollbackOutcome> _rollbackBudgetUpdate(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final row = await (db.select(db.budgets)..where((b) => b.id.equals(audit.entityId))).getSingleOrNull();
    if (row == null) return const RollbackOutcome(status: 'conflict', message: '预算不存在或已删除');
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterLimit = (after['limit_cents'] as num?)?.toInt();
    final beforeLimit = (before['limit_cents'] as num?)?.toInt();
    if (beforeLimit == null || afterLimit == null) {
      return const RollbackOutcome(status: 'conflict', message: '审计记录缺少预算快照');
    }
    final sameLimit = row.limitCents == afterLimit;
    final unchanged = afterUpdated != null && row.updatedAt == afterUpdated && sameLimit;
    final restorable = <String>[if (sameLimit && beforeLimit != afterLimit) 'limit_cents'];
    if (restorable.isEmpty) {
      return const RollbackOutcome(status: 'conflict', message: '没有可回滚的字段（上限已被后续修改）');
    }
    if (fields == null && !unchanged) {
      return RollbackOutcome(
        status: 'conflict',
        message: '该预算在 AI 写入后已被修改，可选部分回滚或放弃',
        restorableFields: restorable,
      );
    }
    if (fields != null && !fields.contains('limit_cents')) {
      return RollbackOutcome(status: 'conflict', message: '所选字段不可回滚', restorableFields: restorable);
    }
    await ledger.upsertBudget(month: row.month, categoryId: row.categoryId, limitCents: beforeLimit);
    return const RollbackOutcome(status: 'rolled_back', message: '已回滚 AI 修改的预算上限', appliedFields: ['limit_cents']);
  }
}
