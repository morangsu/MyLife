import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../journal/data/journal_repository.dart';
import '../../ledger/data/ledger_repository.dart';
import '../../todo/data/todo_repository.dart';
import '../../../core/app_strings.dart';

part 'ai_audit_service_rollback.dart';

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
    if (row == null) return RollbackOutcome(status: 'not_found', message: AppStrings.trData('审计记录不存在'));
    if (row.actor != 'ai') {
      return RollbackOutcome(status: 'forbidden', message: AppStrings.trData('只能回滚 AI 写入的审计记录'));
    }
    final nowMs = clock.now().millisecondsSinceEpoch;
    try {
      if (row.action == 'create') return await _rollbackCreate(row, nowMs);
      return await _rollbackUpdate(row, fields, nowMs);
    } catch (e) {
      return RollbackOutcome(status: 'conflict', message: '${AppStrings.trData('回滚失败：')}$e');
    }
  }

  Future<RollbackOutcome> _rollbackCreate(AiAuditLog audit, int nowMs) =>
      AiAuditRollback(this).rollbackCreateImpl(audit, nowMs);

  Future<RollbackOutcome> _rollbackUpdate(AiAuditLog audit, List<String>? fields, int nowMs) =>
      AiAuditRollback(this).rollbackUpdateImpl(audit, fields, nowMs);

  Future<RollbackOutcome> _rollbackTransactionUpdate(
          AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) =>
      AiAuditRollback(this).rollbackTransactionUpdateImpl(audit, before, after, fields, nowMs);

  Future<RollbackOutcome> _rollbackTodoUpdate(
          AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) =>
      AiAuditRollback(this).rollbackTodoUpdateImpl(audit, before, after, fields, nowMs);

  Future<RollbackOutcome> _rollbackJournalUpdate(
          AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) =>
      AiAuditRollback(this).rollbackJournalUpdateImpl(audit, before, after, fields, nowMs);

  Future<RollbackOutcome> _rollbackBudgetUpdate(
          AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) =>
      AiAuditRollback(this).rollbackBudgetUpdateImpl(audit, before, after, fields, nowMs);
}
