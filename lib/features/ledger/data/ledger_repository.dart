import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
part 'ledger_repository_helpers.dart';
part 'ledger_repository_budget.dart';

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

  Stream<List<Transaction>> watchMonth(String month) {
    final q = db.select(db.transactions)
      ..where((t) => t.deletedAt.isNull() & t.localDate.like('$month-%'))
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]);
    return q.watch();
  }

  Stream<List<Transaction>> watchRecent({int limit = 200}) {
    final q = db.select(db.transactions)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])
      ..limit(limit);
    return q.watch();
  }

  Future<Transaction?> getById(int id) async {
    return (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// 新建流水（用户/导入/OCR 路径；AI 白名单由 tools_registry 约束，见设计 §4.4）。
  Future<int> createTransaction({
    required String kind,
    required int amountCents,
    required DateTime occurredAt,
    int? categoryId,
    List<String> tags = const [],
    String? note,
    String subtype = 'plain',
    String source = 'manual',
    int? refundOfId,
    int? creditCardBillId,
    bool aiGenerated = false,
  }) async {
    if (kind != 'income' && kind != 'expense' && kind != 'transfer') {
      throw ArgumentError('kind 不合法');
    }
    if (subtype == 'credit_card_repayment' && kind != 'transfer') {
      throw ArgumentError('还款流水必须是 transfer');
    }
    if (refundOfId != null && kind != 'income') {
      throw ArgumentError('只有收入可挂退款关联');
    }
    if (amountCents <= 0) throw ArgumentError('金额必须大于 0');
    Money.cents(amountCents); // 校验上限与非负
    final now = clock.now();
    final nowMs = now.millisecondsSinceEpoch;
    final dateStr = localDate(occurredAt);

    final createdId = await db.transaction(() async {
      if (categoryId != null) {
        final cat = await (db.select(db.categories)..where((c) => c.id.equals(categoryId))).getSingleOrNull();
        if (cat == null) throw StateError('分类不存在');
      }
      final id = await db.into(db.transactions).insert(TransactionsCompanion.insert(
            kind: kind,
            subtype: Value(subtype),
            amountCents: amountCents,
            refundOfId: Value(refundOfId),
            creditCardBillId: Value(creditCardBillId),
            categoryId: Value(categoryId),
            tagsJson: Value(TagService.encode(tags)),
            note: Value(note),
            occurredAt: occurredAt.millisecondsSinceEpoch,
            localDate: dateStr,
            source: Value(source),
            aiGenerated: Value(aiGenerated),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await this.tags.sync(tags);
      await _audit(
        actor: source == 'ai' ? 'ai' : (source == 'ocr' ? 'ocr' : 'user'),
        action: 'create',
        entityType: 'transaction',
        entityId: id,
        after: _txnSnapshot(kind, amountCents, categoryId, tags, note, dateStr),
      );
      await _checkBudgetAlerts(monthKey(occurredAt));
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('transaction', createdId));
    return createdId;
  }

  /// 用户编辑（金额/分类/标签/日期/备注）。回本金额变更走 RepaymentRepository.updateAmount。
  Future<void> updateTransaction({
    required int id,
    int? amountCents,
    int? categoryId,
    bool clearCategory = false,
    List<String>? tags,
    String? note,
    DateTime? occurredAt,
  }) async {
    final now = clock.now();
    final nowMs = now.millisecondsSinceEpoch;
    await db.transaction(() async {
      final before = await getById(id);
      if (before == null || before.deletedAt != null) throw StateError('流水不存在');
      final companion = TransactionsCompanion(
        amountCents: amountCents != null ? Value(amountCents) : const Value.absent(),
        categoryId: clearCategory
            ? const Value(null)
            : (categoryId != null ? Value(categoryId) : const Value.absent()),
        tagsJson: tags != null ? Value(TagService.encode(tags)) : const Value.absent(),
        note: note != null ? Value(note) : const Value.absent(),
        occurredAt: occurredAt != null ? Value(occurredAt.millisecondsSinceEpoch) : const Value.absent(),
        localDate: occurredAt != null ? Value(localDate(occurredAt)) : const Value.absent(),
        updatedAt: Value(nowMs),
      );
      if (amountCents != null) Money.cents(amountCents);
      if (categoryId != null) {
        final cat = await (db.select(db.categories)..where((c) => c.id.equals(categoryId))).getSingleOrNull();
        if (cat == null) throw StateError('分类不存在');
      }
      await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(companion);
      if (tags != null) await this.tags.sync(tags);
      await _audit(
        actor: 'user',
        action: 'update',
        entityType: 'transaction',
        entityId: id,
        before: _txnSnapshot(before.kind, before.amountCents, before.categoryId,
            TagService.decode(before.tagsJson), before.note, before.localDate),
        after: _txnSnapshot(before.kind, amountCents ?? before.amountCents,
            clearCategory ? null : (categoryId ?? before.categoryId),
            tags ?? TagService.decode(before.tagsJson), note ?? before.note,
            occurredAt != null ? localDate(occurredAt) : before.localDate),
      );
      await _checkBudgetAlerts(before.localDate.substring(0, 7));
      if (occurredAt != null) await _checkBudgetAlerts(monthKey(occurredAt));
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('transaction', id));
  }

  /// 软删除（进入回收站）。
  Future<void> softDeleteTransaction(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.transactions)..where((t) => t.id.equals(id)))
        .write(TransactionsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)));
  }

  Future<void> restoreTransaction(int id) async {
    await (db.update(db.transactions)..where((t) => t.id.equals(id)))
        .write(const TransactionsCompanion(deletedAt: Value(null)));
  }

  /// 退款（RFC-006）：事务内重新聚合 + 校验 + 插入，原子防并发超额。
  Future<int> createRefund({
    required int originalId,
    required int amountCents,
    required DateTime occurredAt,
    String? note,
  }) async {
    Money.cents(amountCents);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final createdId = await db.transaction(() async {
      final orig = await getById(originalId);
      if (orig == null || orig.deletedAt != null) throw StateError('原支出不存在');
      if (orig.kind != 'expense') throw StateError('只能对支出退款');
      final refunds = await (db.select(db.transactions)
            ..where((t) =>
                t.refundOfId.equals(originalId) &
                t.deletedAt.isNull() &
                t.kind.equals('income')))
          .get();
      final refunded = refunds.fold<int>(0, (a, b) => a + b.amountCents);
      if (amountCents > orig.amountCents - refunded) {
        throw StateError('退款额不可超过剩余可退');
      }
      final id = await db.into(db.transactions).insert(TransactionsCompanion.insert(
            kind: 'income',
            amountCents: amountCents,
            occurredAt: occurredAt.millisecondsSinceEpoch,
            localDate: localDate(occurredAt),
            refundOfId: Value(originalId),
            note: Value(note),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await _audit(
        actor: 'user',
        action: 'create',
        entityType: 'transaction',
        entityId: id,
        after: jsonEncode({'refund_of_id': originalId, 'amount_cents': amountCents}),
      );
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('transaction', createdId));
    return createdId;
  }

  /// 已退合计（含被删退款不参与）。
  Future<int> refundedTotal(int originalId) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.refundOfId.equals(originalId) & t.deletedAt.isNull() & t.kind.equals('income')))
        .get();
    return rows.fold<int>(0, (a, b) => a + b.amountCents);
  }

  // ---------- 统计 / 报表 ----------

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
