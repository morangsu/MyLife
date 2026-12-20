import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../health/domain/exercise_catalog.dart';
import '../../health/domain/food_catalog.dart';
import '../../health/domain/health_models.dart';
import '../../journal/data/journal_repository.dart';
import '../../ledger/data/ledger_repository.dart';
import '../../todo/data/todo_repository.dart';
import 'tools_registry.dart';
import '../../../core/app_strings.dart';
part 'ai_tool_executor_health.dart';
part 'ai_tool_executor_parsing.dart';
part 'ai_tool_executor_ledger.dart';
part 'ai_tool_executor_timeline.dart';

/// AI 工具调用被红线/白名单拒绝时抛出。
class AiToolViolation implements Exception {
  final String message;
  const AiToolViolation(this.message);
  @override
  String toString() => '${AppStrings.trData('AI 工具拒绝：')}$message';
}

class AiToolResult {
  final String tool;
  final String entityType;
  final int entityId;
  final String action;
  final int auditId;
  final List<String> strippedFields;
  final List<String> appliedFields;
  final Map<String, dynamic>? before;
  final Map<String, dynamic>? after;

  const AiToolResult({
    required this.tool,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.auditId,
    required this.strippedFields,
    required this.appliedFields,
    this.before,
    this.after,
  });
}

/// AI 工具执行器（RFC-012/016/021）：
/// - 字段先按 tools_registry 白名单过滤（白名单外一律剥离并记录）
/// - 所有写入 + ai_audit_logs 同事务提交；副作用经统一 domain 仓储完成
/// - AI 不执行任何删除；回滚由用户在 UI 触发（见 AiAuditService）
class AiToolExecutor {
  final AppDatabase db;
  final Clock clock;
  final TagService tags;
  final LedgerRepository ledger;
  final TodoRepository todo;
  final JournalRepository journal;

  /// 事务提交后的钩子回调（如 enqueueEmbedding）；未接入 BGE 时可为空。
  final void Function(String tool, String hook, String entityType, int entityId)? onPostCommit;

  AiToolExecutor({
    required this.db,
    required this.clock,
    required this.tags,
    required this.ledger,
    required this.todo,
    required this.journal,
    this.onPostCommit,
  });

  Future<AiToolResult> execute(String toolName, Map<String, dynamic> rawArgs, {int? targetId}) async {
    final spec = aiToolByName(toolName);
    if (spec == null) throw AiToolViolation('${AppStrings.trData('未注册的工具：')}$toolName');
    if (spec.readOnly) throw AiToolViolation('$toolName${AppStrings.trData(' 为只读工具，由独立检索层处理')}');
    final args = <String, dynamic>{};
    final stripped = <String>[];
    rawArgs.forEach((k, v) {
      if (aiFieldRejection(spec, k) == null) {
        args[k] = v;
      } else {
        stripped.add(k);
      }
    });
    AiToolResult result;
    switch (toolName) {
      case 'createTransaction':
        result = await _createTransaction(spec, args, stripped);
      case 'updateTransactionAmount':
        result = await _updateTransactionAmount(spec, args, stripped, targetId);
      case 'upsertBudget':
        result = await _upsertBudget(spec, args, stripped);
      case 'createJournal':
        result = await _createJournal(spec, args, stripped);
      case 'createTodo':
        result = await _createTodo(spec, args, stripped);
      case 'updateTodo':
        result = await _updateTodo(spec, args, stripped, targetId);
      case 'createDietEntry':
        result = await _createDietEntry(spec, args, stripped);
      case 'createExerciseEntry':
        result = await _createExerciseEntry(spec, args, stripped);
      default:
        throw AiToolViolation('${AppStrings.trData('未实现的工具：')}$toolName');
    }
    for (final hook in spec.postCommitHooks) {
      onPostCommit?.call(toolName, hook, result.entityType, result.entityId);
    }
    return result;
  }

  // ---------- createTransaction ----------

  Future<AiToolResult> _createTransaction(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) => AiToolExecutorLedger(this).createTransactionImpl(spec, a, stripped);
  Future<AiToolResult> _updateTransactionAmount(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped, int? targetId) => AiToolExecutorLedger(this).updateTransactionAmountImpl(spec, a, stripped, targetId);
  Future<AiToolResult> _upsertBudget(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) => AiToolExecutorLedger(this).upsertBudgetImpl(spec, a, stripped);

  Future<AiToolResult> _createJournal(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) => AiToolExecutorTimeline(this).createJournalImpl(spec, a, stripped);
  Future<AiToolResult> _createTodo(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) => AiToolExecutorTimeline(this).createTodoImpl(spec, a, stripped);
  Future<AiToolResult> _updateTodo(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped, int? targetId) => AiToolExecutorTimeline(this).updateTodoImpl(spec, a, stripped, targetId);

  Future<AiToolResult> _createDietEntry(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) => AiToolExecutorHealth(this).createDietEntryImpl(spec, a, stripped);
  Future<AiToolResult> _createExerciseEntry(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) => AiToolExecutorHealth(this).createExerciseEntryImpl(spec, a, stripped);

  Future<int> _audit({
    required String action,
    required String entityType,
    required int entityId,
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
  }) {
    return db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
          actor: 'ai',
          action: action,
          entityType: entityType,
          entityId: entityId,
          beforeJson: Value(before == null ? null : jsonEncode(before)),
          afterJson: Value(after == null ? null : jsonEncode(after)),
          createdAt: clock.now().millisecondsSinceEpoch,
        ));
  }

}
