part of 'ledger_repository.dart';

/// 账目仓库：预算历史/监听/写入/删除与预算提醒检查（从主文件拆出）。
extension LedgerRepositoryBudget on LedgerRepository {
  Future<List<BudgetHistoryPoint>> budgetHistoryImpl(String endMonth, {int months = 4}) async {
    final parts = endMonth.split('-');
    final y = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    final out = <BudgetHistoryPoint>[];
    for (var i = months - 1; i >= 0; i--) {
      out.add(await _budgetHistoryPoint(monthKey(DateTime(y, m - i, 1))));
    }
    return out;
  }

  Future<BudgetHistoryPoint> budgetHistoryPointImpl(String month) async {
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

  Stream<List<Budget>> watchBudgetsImpl(String month) {
    final q = db.select(db.budgets)
      ..where((b) => b.month.equals(month))
      ..orderBy([(b) => OrderingTerm.asc(b.categoryId)]);
    return q.watch();
  }

  Stream<List<BudgetAlert>> watchBudgetAlertsImpl(String month) {
    final q = db.select(db.budgetAlerts)..where((a) => a.month.equals(month));
    return q.watch();
  }

  Future<int> spentForCategoryImpl(String month, int categoryId) async {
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
  Future<void> upsertBudgetImpl({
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

  Future<void> deleteBudgetImpl(int id) async {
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
  Future<List<BudgetAlertEvent>> checkBudgetAlertsImpl(String month) => _checkBudgetAlerts(month);

  Future<List<BudgetAlertEvent>> checkBudgetAlertsInternalImpl(String month) async {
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
}
