part of 'ledger_repository.dart';

/// 账目仓库：月度汇总/分类统计与分类管理方法（从主文件拆出）。
extension LedgerRepositoryHelpers on LedgerRepository {
  Future<LedgerSummary> summaryForMonthImpl(String month) async {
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
  Future<Map<int?, int>> expenseByCategoryImpl(String month) async {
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
  Future<int> creditCardRepaymentTotalImpl(String month) async {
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

  Stream<List<Category>> watchCategoriesImpl({bool includeArchived = false}) {
    final q = db.select(db.categories)
      ..where((c) => includeArchived ? const Constant(true) : c.archivedAt.isNull())
      ..orderBy([(c) => OrderingTerm.asc(c.name)]);
    return q.watch();
  }

  Future<int> addCategoryImpl(String name, {int? parentId}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('分类名不能为空');
    return db.into(db.categories).insert(CategoriesCompanion.insert(name: n, parentId: Value(parentId)));
  }

  Future<void> renameCategoryImpl(int id, String name) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('分类名不能为空');
    await (db.update(db.categories)..where((c) => c.id.equals(id))).write(CategoriesCompanion(name: Value(n)));
  }

  /// 归档（RFC-025：不物理删除）。
  Future<void> archiveCategoryImpl(int id) async {
    await (db.update(db.categories)..where((c) => c.id.equals(id)))
        .write(CategoriesCompanion(archivedAt: Value(clock.now().millisecondsSinceEpoch)));
  }

  // ---------- 预算 ----------

  /// 预算历史对比（优化 6）：返回 [endMonth] 往前 [months] 个月（含 endMonth，旧→新）的汇总。
}
