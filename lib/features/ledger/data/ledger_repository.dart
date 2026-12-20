import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
part 'ledger_repository_helpers.dart';
part 'ledger_repository_budget.dart';
part 'ledger_repository_queries.dart';
part 'ledger_repository_refunds.dart';
part 'ledger_repository_transactions.dart';

/// 预算提醒事件（去抖新增时产生）。
class BudgetAlertEvent {
  final String month;
  final int categoryId;
  final String kind; // 'near' | 'over'
  final int limitCents;
  final int spentCents;

  const BudgetAlertEvent({
    required this.month,
    required this.categoryId,
    required this.kind,
    required this.limitCents,
    required this.spentCents,
  });
}

/// 预算历史对比点（优化 6）：某月总预算/分类预算合计/实际支出/接近与超支预算数。
class BudgetHistoryPoint {
  final String month;
  final int? totalBudgetCents;
  final int categoryBudgetTotalCents;
  final int spentCents;
  final int nearCount;
  final int overCount;

  const BudgetHistoryPoint({
    required this.month,
    required this.totalBudgetCents,
    required this.categoryBudgetTotalCents,
    required this.spentCents,
    required this.nearCount,
    required this.overCount,
  });
}

class LedgerSummary {
  final int incomeCents;
  final int expenseCents;
  final int refundCents;

  const LedgerSummary({
    required this.incomeCents,
    required this.expenseCents,
    required this.refundCents,
  });

  int get balanceCents => incomeCents - expenseCents;
  int get netExpenseCents => expenseCents - refundCents;
}

/// 记账数据层：统一流水、分类、退款、预算、报表（§5.2 / §5.10 / §6.1）。
class LedgerRepository {
  final AppDatabase db;
  final Clock clock;
  final TagService tags;

  LedgerRepository(this.db, this.clock, this.tags);

  /// 预算提醒回调（去抖新增时触发，供本地通知使用）。
  void Function(List<BudgetAlertEvent> events)? onBudgetAlerts;

  /// 语义索引入队回调（create/update 后触发，供后台向量化使用）。
  void Function(String entityType, int entityId)? onEmbeddingNeeded;

  // ---------- 流水 ----------

  Stream<List<Transaction>> watchMonth(String month) => LedgerRepositoryQueries(this).watchMonthImpl(month);
  Stream<List<Transaction>> watchRecent({int limit = 200}) => LedgerRepositoryQueries(this).watchRecentImpl(limit: limit);
  Future<Transaction?> getById(int id) => LedgerRepositoryQueries(this).getByIdImpl(id);
  Future<void> softDeleteTransaction(int id) => LedgerRepositoryQueries(this).softDeleteTransactionImpl(id);
  Future<void> restoreTransaction(int id) => LedgerRepositoryQueries(this).restoreTransactionImpl(id);
  Stream<List<Category>> watchCategories({bool includeArchived = false}) => LedgerRepositoryHelpers(this).watchCategoriesImpl(includeArchived: includeArchived);
  Future<LedgerSummary> summaryForMonth(String month) => LedgerRepositoryHelpers(this).summaryForMonthImpl(month);
  Future<Map<int?, int>> expenseByCategory(String month) => LedgerRepositoryHelpers(this).expenseByCategoryImpl(month);
  Future<int> creditCardRepaymentTotal(String month) => LedgerRepositoryHelpers(this).creditCardRepaymentTotalImpl(month);
  Future<int> addCategory(String name, {int? parentId}) => LedgerRepositoryHelpers(this).addCategoryImpl(name, parentId: parentId);
  Future<void> renameCategory(int id, String name) => LedgerRepositoryHelpers(this).renameCategoryImpl(id, name);
  Future<void> archiveCategory(int id) => LedgerRepositoryHelpers(this).archiveCategoryImpl(id);
  Future<List<BudgetHistoryPoint>> budgetHistory(String endMonth, {int months = 4}) => LedgerRepositoryBudget(this).budgetHistoryImpl(endMonth, months: months);
  Future<BudgetHistoryPoint> _budgetHistoryPoint(String month) => LedgerRepositoryBudget(this).budgetHistoryPointImpl(month);
  Stream<List<Budget>> watchBudgets(String month) => LedgerRepositoryBudget(this).watchBudgetsImpl(month);
  Stream<List<BudgetAlert>> watchBudgetAlerts(String month) => LedgerRepositoryBudget(this).watchBudgetAlertsImpl(month);
  Future<int> spentForCategory(String month, int categoryId) => LedgerRepositoryBudget(this).spentForCategoryImpl(month, categoryId);
  Future<void> upsertBudget({required String month, required int categoryId, required int limitCents}) => LedgerRepositoryBudget(this).upsertBudgetImpl(month: month, categoryId: categoryId, limitCents: limitCents);
  Future<void> deleteBudget(int id) => LedgerRepositoryBudget(this).deleteBudgetImpl(id);
  Future<List<BudgetAlertEvent>> checkBudgetAlerts(String month) => LedgerRepositoryBudget(this).checkBudgetAlertsImpl(month);
  Future<List<BudgetAlertEvent>> _checkBudgetAlerts(String month) => LedgerRepositoryBudget(this).checkBudgetAlertsInternalImpl(month);
  Future<int> createRefund({required int originalId, required int amountCents, required DateTime occurredAt, String? note}) => LedgerRepositoryRefunds(this).createRefundImpl(originalId: originalId, amountCents: amountCents, occurredAt: occurredAt, note: note);
  Future<int> refundedTotal(int originalId) => LedgerRepositoryRefunds(this).refundedTotalImpl(originalId);
  Future<int> createTransaction({required String kind, required int amountCents, required DateTime occurredAt, int? categoryId, List<String> tags = const [], String? note, String subtype = 'plain', String source = 'manual', int? refundOfId, int? creditCardBillId, bool aiGenerated = false}) => LedgerRepositoryTransactions(this).createTransactionImpl(kind: kind, amountCents: amountCents, occurredAt: occurredAt, categoryId: categoryId, tags: tags, note: note, subtype: subtype, source: source, refundOfId: refundOfId, creditCardBillId: creditCardBillId, aiGenerated: aiGenerated);
  Future<void> updateTransaction({required int id, int? amountCents, int? categoryId, bool clearCategory = false, List<String>? tags, String? note, DateTime? occurredAt}) => LedgerRepositoryTransactions(this).updateTransactionImpl(id: id, amountCents: amountCents, categoryId: categoryId, clearCategory: clearCategory, tags: tags, note: note, occurredAt: occurredAt);

  Future<void> _audit({
    required String actor,
    required String action,
    required String entityType,
    required int entityId,
    String? before,
    String? after,
  }) async {
    await db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
          actor: actor,
          action: action,
          entityType: entityType,
          entityId: entityId,
          beforeJson: Value(before),
          afterJson: Value(after),
          createdAt: clock.now().millisecondsSinceEpoch,
        ));
  }

  String _txnSnapshot(String kind, int amountCents, int? categoryId, List<String> tags, String? note, String localDate) {
    return jsonEncode({
      'kind': kind,
      'amount_cents': amountCents,
      'category_id': categoryId,
      'tags': tags,
      'note': note,
      'local_date': localDate,
    });
  }
}
