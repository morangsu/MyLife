part of 'credit_repository.dart';

/// 信用卡仓库：卡片/账单监听、查询与软删除辅助（从主文件拆出）。
extension CreditRepositoryHelpers on CreditRepository {
  Stream<List<CreditCard>> watchCardsImpl() {
    final q = db.select(db.creditCards)
      ..where((c) => c.deletedAt.isNull() & c.status.equals('active'))
      ..orderBy([(c) => OrderingTerm.asc(c.id)]);
    return q.watch();
  }

  Future<CreditCard?> getCardImpl(int id) async {
    return (db.select(db.creditCards)..where((c) => c.id.equals(id))).getSingleOrNull();
  }

  Future<void> softDeleteCardImpl(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.creditCards)..where((c) => c.id.equals(id)))
        .write(CreditCardsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)));
  }

  // ---------- 账单 ----------

  Stream<List<CreditCardBill>> watchBillsImpl(int cardId) {
    final q = db.select(db.creditCardBills)
      ..where((b) => b.cardId.equals(cardId) & b.deletedAt.isNull())
      ..orderBy([(b) => OrderingTerm.desc(b.statementMonth)]);
    return q.watch();
  }

  /// 汇总该卡所有未删除账单：待还合计、累计已还、最近一期账单金额。

  Future<CreditCardBill?> getBillImpl(int id) async {
    return (db.select(db.creditCardBills)..where((b) => b.id.equals(id))).getSingleOrNull();
  }

  /// 每账期自动建占位账单（金额 NULL 待填，due_date 按 due_day clamp；已有不覆盖）。

  Future<int> paidTotalImpl(int billId) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.creditCardBillId.equals(billId) &
              t.subtype.equals('credit_card_repayment') &
              t.kind.equals('transfer')))
        .get();
    return rows.fold<int>(0, (a, b) => a + b.amountCents);
  }

  /// 确认还款：同事务生成 transfer 流水 + 更新账单指针与状态（§6.7）。

  Future<void> checkOverdueImpl() async {
    final today = localDate(clock.now());
    final rows = await (db.select(db.creditCardBills)
          ..where((b) =>
              b.deletedAt.isNull() &
              b.dueDate.isSmallerThanValue(today) &
              b.status.isIn(['pending', 'partial'])))
        .get();
    for (final b in rows) {
      await (db.update(db.creditCardBills)..where((x) => x.id.equals(b.id)))
          .write(const CreditCardBillsCompanion(status: Value('overdue')));
    }
  }

  Future<void> softDeleteBillImpl(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.creditCardBills)..where((b) => b.id.equals(id)))
        .write(CreditCardBillsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)));
  }
}
