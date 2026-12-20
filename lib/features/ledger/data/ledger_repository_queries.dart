part of 'ledger_repository.dart';

/// 账目仓库：月份/近期监听、按 ID 查询与软删除/恢复（从主文件拆出）。
extension LedgerRepositoryQueries on LedgerRepository {
  Stream<List<Transaction>> watchMonthImpl(String month) {
    final q = db.select(db.transactions)
      ..where((t) => t.deletedAt.isNull() & t.localDate.like('$month-%'))
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]);
    return q.watch();
  }

  Stream<List<Transaction>> watchRecentImpl({int limit = 200}) {
    final q = db.select(db.transactions)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])
      ..limit(limit);
    return q.watch();
  }

  Future<Transaction?> getByIdImpl(int id) async {
    return (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// 新建流水（用户/导入/OCR 路径；AI 白名单由 tools_registry 约束，见设计 §4.4）。

  Future<void> softDeleteTransactionImpl(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.transactions)..where((t) => t.id.equals(id)))
        .write(TransactionsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)));
  }

  Future<void> restoreTransactionImpl(int id) async {
    await (db.update(db.transactions)..where((t) => t.id.equals(id)))
        .write(const TransactionsCompanion(deletedAt: Value(null)));
  }

  /// 退款（RFC-006）：事务内重新聚合 + 校验 + 插入，原子防并发超额。
}
