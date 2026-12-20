import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';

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

  Future<LedgerSummary> summaryForMonth(String month) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.localDate.like('$month-%') &
              t.kind.isIn(['income', 'expense'])))
        .get();
    var income = 0, expense = 0, refund = 0;
    for (final r in rows) {
      if (r.kind == 'income') {
        income += r.amountCents;
        if (r.refundOfId != null) refund += r.amountCents;
      } else if (r.kind == 'expense') {
        expense += r.amountCents;
      }
    }
    return LedgerSummary(incomeCents: income, expenseCents: expense, refundCents: refund);
  }

  /// 分类支出占比（只统计 expense，排除 transfer）。
  Future<Map<int?, int>> expenseByCategory(String month) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.localDate.like('$month-%') &
              t.kind.equals('expense')))
        .get();
    final map = <int?, int>{};
    for (final r in rows) {
      map[r.categoryId] = (map[r.categoryId] ?? 0) + r.amountCents;
    }
    return map;
  }

  /// 信用卡还款汇总（与收支物理隔离）。
  Future<int> creditCardRepaymentTotal(String month) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.localDate.like('$month-%') &
              t.kind.equals('transfer') &
              t.subtype.equals('credit_card_repayment')))
        .get();
    return rows.fold<int>(0, (a, b) => a + b.amountCents);
  }

  // ---------- 分类 ----------

  Stream<List<Category>> watchCategories({bool includeArchived = false}) {
    final q = db.select(db.categories)
      ..where((c) => includeArchived ? const Constant(true) : c.archivedAt.isNull())
      ..orderBy([(c) => OrderingTerm.asc(c.name)]);
    return q.watch();
  }

  Future<int> addCategory(String name, {int? parentId}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('分类名不能为空');
    return db.into(db.categories).insert(CategoriesCompanion.insert(name: n, parentId: Value(parentId)));
  }

  Future<void> renameCategory(int id, String name) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('分类名不能为空');
    await (db.update(db.categories)..where((c) => c.id.equals(id))).write(CategoriesCompanion(name: Value(n)));
  }

  /// 归档（RFC-025：不物理删除）。
  Future<void> archiveCategory(int id) async {
    await (db.update(db.categories)..where((c) => c.id.equals(id)))
        .write(CategoriesCompanion(archivedAt: Value(clock.now().millisecondsSinceEpoch)));
  }

  // ---------- 预算 ----------

  /// 预算历史对比（优化 6）：返回 [endMonth] 往前 [months] 个月（含 endMonth，旧→新）的汇总。
  Future<List<BudgetHistoryPoint>> budgetHistory(String endMonth, {int months = 4}) async {
    final parts = endMonth.split('-');
    final y = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    final out = <BudgetHistoryPoint>[];
    for (var i = months - 1; i >= 0; i--) {
      out.add(await _budgetHistoryPoint(monthKey(DateTime(y, m - i, 1))));
    }
    return out;
  }

  Future<BudgetHistoryPoint> _budgetHistoryPoint(String month) async {
    final budgets = await (db.select(db.budgets)..where((b) => b.month.equals(month))).get();
    int? totalBudget;
    var categoryTotal = 0;
    var near = 0;
    var over = 0;
    for (final b in budgets) {
      if (b.categoryId == 0) {
        totalBudget = b.limitCents;
      } else {
        categoryTotal += b.limitCents;
      }
      final spent = await spentForCategory(month, b.categoryId);
      final nearThreshold = (b.limitCents * 80) ~/ 100;
      if (spent > b.limitCents) {
        over++;
      } else if (nearThreshold > 0 && spent >= nearThreshold) {
        near++;
      }
    }
    final summary = await summaryForMonth(month);
    return BudgetHistoryPoint(
      month: month,
      totalBudgetCents: totalBudget,
      categoryBudgetTotalCents: categoryTotal,
      spentCents: summary.expenseCents,
      nearCount: near,
      overCount: over,
    );
  }

  Stream<List<Budget>> watchBudgets(String month) {
    final q = db.select(db.budgets)
      ..where((b) => b.month.equals(month))
      ..orderBy([(b) => OrderingTerm.asc(b.categoryId)]);
    return q.watch();
  }

  Stream<List<BudgetAlert>> watchBudgetAlerts(String month) {
    final q = db.select(db.budgetAlerts)..where((a) => a.month.equals(month));
    return q.watch();
  }

  Future<int> spentForCategory(String month, int categoryId) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.localDate.like('$month-%') &
              t.kind.equals('expense') &
              (categoryId == 0
                  ? const Constant(true)
                  : t.categoryId.equals(categoryId))))
        .get();
    return rows.fold<int>(0, (a, b) => a + b.amountCents);
  }

  /// 预算写入唯一入口（RFC-001）：categoryId==0 总预算；否则分类必须存在；limit>0。
  Future<void> upsertBudget({
    required String month,
    required int categoryId,
    required int limitCents,
  }) async {
    if (limitCents <= 0) throw ArgumentError('预算上限必须大于 0');
    if (categoryId != 0) {
      final cat = await (db.select(db.categories)..where((c) => c.id.equals(categoryId))).getSingleOrNull();
      if (cat == null) throw ArgumentError('分类不存在');
    }
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      final existing = await (db.select(db.budgets)
            ..where((b) => b.month.equals(month) & b.categoryId.equals(categoryId)))
          .getSingleOrNull();
      if (existing == null) {
        await db.into(db.budgets).insert(BudgetsCompanion.insert(
              month: month,
              categoryId: Value(categoryId),
              limitCents: limitCents,
              createdAt: nowMs,
              updatedAt: nowMs,
            ));
      } else {
        await (db.update(db.budgets)..where((b) => b.id.equals(existing.id))).write(
          BudgetsCompanion(limitCents: Value(limitCents), updatedAt: Value(nowMs)),
        );
      }
      // 重置该 (month, category) 的去抖标记（RFC-017），并当场补一次判断。
      await (db.delete(db.budgetAlerts)
            ..where((a) => a.month.equals(month) & a.categoryId.equals(categoryId)))
          .go();
      await _checkBudgetAlerts(month);
    });
  }

  Future<void> deleteBudget(int id) async {
    await db.transaction(() async {
      final b = await (db.select(db.budgets)..where((x) => x.id.equals(id))).getSingleOrNull();
      if (b == null) return;
      await (db.delete(db.budgets)..where((x) => x.id.equals(id))).go();
      await (db.delete(db.budgetAlerts)
            ..where((a) => a.month.equals(b.month) & a.categoryId.equals(b.categoryId)))
          .go();
    });
  }

  /// 预算去抖：每个 (month, category) 接近(80%)与超支各提醒一次，NULL=未提醒。
  /// 返回本次新触发的提醒事件（供本地通知 / catchUp 使用）。
  Future<List<BudgetAlertEvent>> checkBudgetAlerts(String month) => _checkBudgetAlerts(month);

  Future<List<BudgetAlertEvent>> _checkBudgetAlerts(String month) async {
    final events = <BudgetAlertEvent>[];
    final budgets = await (db.select(db.budgets)..where((b) => b.month.equals(month))).get();
    for (final b in budgets) {
      final spent = await spentForCategory(month, b.categoryId);
      final nearThreshold = (b.limitCents * 80) ~/ 100;
      final alert = await (db.select(db.budgetAlerts)
            ..where((a) => a.month.equals(month) & a.categoryId.equals(b.categoryId)))
          .getSingleOrNull();
      var near = alert?.nearNotified;
      var over = alert?.overNotified;
      final nowMs = clock.now().millisecondsSinceEpoch;
      var changed = false;
      if (near == null && spent >= nearThreshold && nearThreshold > 0) {
        near = nowMs;
        changed = true;
        events.add(BudgetAlertEvent(
            month: month, categoryId: b.categoryId, kind: 'near', limitCents: b.limitCents, spentCents: spent));
      }
      if (over == null && spent > b.limitCents) {
        over = nowMs;
        changed = true;
        events.add(BudgetAlertEvent(
            month: month, categoryId: b.categoryId, kind: 'over', limitCents: b.limitCents, spentCents: spent));
      }
      if (!changed) continue;
      if (alert == null) {
        await db.into(db.budgetAlerts).insert(BudgetAlertsCompanion.insert(
              month: month,
              categoryId: Value(b.categoryId),
              nearNotified: Value(near),
              overNotified: Value(over),
            ));
      } else {
        await (db.update(db.budgetAlerts)
              ..where((a) => a.month.equals(month) & a.categoryId.equals(b.categoryId)))
            .write(BudgetAlertsCompanion(
          nearNotified: Value(near),
          overNotified: Value(over),
        ));
      }
    }
    if (events.isNotEmpty) scheduleMicrotask(() => onBudgetAlerts?.call(events));
    return events;
  }

  // ---------- 审计 ----------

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
