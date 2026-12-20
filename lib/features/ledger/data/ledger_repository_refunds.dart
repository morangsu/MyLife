part of 'ledger_repository.dart';

/// 账目仓库：退款创建与已退金额统计（从主文件拆出）。
extension LedgerRepositoryRefunds on LedgerRepository {
  Future<int> createRefundImpl({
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
  Future<int> refundedTotalImpl(int originalId) async {
    final rows = await (db.select(db.transactions)
          ..where((t) =>
              t.refundOfId.equals(originalId) & t.deletedAt.isNull() & t.kind.equals('income')))
        .get();
    return rows.fold<int>(0, (a, b) => a + b.amountCents);
  }

  // ---------- 统计 / 报表 ----------

}
