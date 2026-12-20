part of 'recycle_bin_repository.dart';

/// 恢复与彻底删除流程（从主文件拆出）。
extension RecycleBinRepositoryPurge on RecycleBinRepository {
  Future<void> restoreImpl(String type, int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      switch (type) {
        case 'transaction':
          await (db.update(db.transactions)..where((t) => t.id.equals(id)))
              .write(TransactionsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'todo':
          await (db.update(db.todos)..where((t) => t.id.equals(id)))
              .write(const TodosCompanion(deletedAt: Value(null)));
        case 'journal':
          final j = await (db.select(db.journals)..where((x) => x.id.equals(id))).getSingleOrNull();
          if (j == null) return;
          final conflict = await (db.select(db.journals)
                ..where((x) => x.localDate.equals(j.localDate) & x.deletedAt.isNull() & x.id.isNotValue(id)))
              .getSingleOrNull();
          if (conflict != null) throw StateError('该日期已有日记，无法恢复（请先处理现有日记）');
          await (db.update(db.journals)..where((x) => x.id.equals(id)))
              .write(const JournalsCompanion(deletedAt: Value(null)));
        case 'credit_card':
          await (db.update(db.creditCards)..where((c) => c.id.equals(id)))
              .write(const CreditCardsCompanion(deletedAt: Value(null)));
        case 'credit_card_bill':
          final b = await (db.select(db.creditCardBills)..where((x) => x.id.equals(id))).getSingleOrNull();
          if (b == null) return;
          final conflict = await (db.select(db.creditCardBills)
                ..where((x) =>
                    x.cardId.equals(b.cardId) &
                    x.statementMonth.equals(b.statementMonth) &
                    x.deletedAt.isNull() &
                    x.id.isNotValue(id)))
              .getSingleOrNull();
          if (conflict != null) throw StateError('该账期已有账单，无法恢复');
          await (db.update(db.creditCardBills)..where((x) => x.id.equals(id)))
              .write(const CreditCardBillsCompanion(deletedAt: Value(null)));
        case 'food':
          await (db.update(db.foods)..where((f) => f.id.equals(id)))
              .write(FoodsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'diet':
          await (db.update(db.dietLogs)..where((d) => d.id.equals(id)))
              .write(DietLogsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'exercise':
          await (db.update(db.exerciseLogs)..where((e) => e.id.equals(id)))
              .write(ExerciseLogsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
        case 'attachment':
          await (db.update(db.attachments)..where((a) => a.id.equals(id)))
              .write(AttachmentsCompanion(deletedAt: const Value(null), updatedAt: Value(nowMs)));
      }
    });
  }

  /// 彻底删除（需 UI 二次确认）。
  Future<void> purgeImpl(String type, int id) async {
    await db.transaction(() async {
      switch (type) {
        case 'transaction':
          await purgeTransactionImpl(id);
        case 'todo':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('todo') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('todo') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.todos)..where((t) => t.id.equals(id))).go();
        case 'journal':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('journal') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('journal') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.journals)..where((j) => j.id.equals(id))).go();
        case 'credit_card_bill':
          await purgeBillImpl(id);
        case 'credit_card':
          final bills = await (db.select(db.creditCardBills)..where((b) => b.cardId.equals(id))).get();
          for (final b in bills) {
            await purgeBillImpl(b.id);
          }
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('credit_card') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.creditCards)..where((c) => c.id.equals(id))).go();
        case 'food':
          await (db.delete(db.foods)..where((f) => f.id.equals(id))).go();
        case 'diet':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('diet') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('diet') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.dietLogs)..where((d) => d.id.equals(id))).go();
        case 'exercise':
          await (db.delete(db.embeddings)
                ..where((e) => e.entityType.equals('exercise') & e.entityId.equals(id)))
              .go();
          await (db.delete(db.aiAuditLogs)
                ..where((a) => a.entityType.equals('exercise') & a.entityId.equals(id)))
              .go();
          await (db.delete(db.exerciseLogs)..where((e) => e.id.equals(id))).go();
        case 'attachment':
          final row = await (db.select(db.attachments)..where((a) => a.id.equals(id))).getSingleOrNull();
          await (db.delete(db.attachments)..where((a) => a.id.equals(id))).go();
          if (row != null) await attachments?.purgeFileIfUnused(row.localPath);
      }
    });
  }

  Future<int> purgeAllImpl() async {
    final entries = await listAll();
    for (final e in entries) {
      await purge(e.type, e.id);
    }
    return entries.length;
  }

  Future<void> purgeBillImpl(int id) async {
    await (db.update(db.transactions)..where((t) => t.creditCardBillId.equals(id)))
        .write(const TransactionsCompanion(creditCardBillId: Value(null)));
    await (db.delete(db.aiAuditLogs)
          ..where((a) => a.entityType.equals('credit_card_bill') & a.entityId.equals(id)))
        .go();
    await (db.delete(db.creditCardBills)..where((b) => b.id.equals(id))).go();
  }

  Future<void> purgeTransactionImpl(int id) async {
    // 断开循环外键（RFC-025）
    await (db.update(db.transactions)..where((t) => t.refundOfId.equals(id)))
        .write(const TransactionsCompanion(refundOfId: Value(null)));
    await (db.update(db.creditCardBills)..where((b) => b.repaymentTxnId.equals(id)))
        .write(const CreditCardBillsCompanion(repaymentTxnId: Value(null)));
    await (db.delete(db.repayableItems)..where((r) => r.transactionId.equals(id))).go();
    await (db.delete(db.usageLogs)..where((u) => u.transactionId.equals(id))).go();
    await (db.delete(db.subscriptions)..where((s) => s.transactionId.equals(id))).go();
    await (db.delete(db.insurances)..where((s) => s.transactionId.equals(id))).go();
    await (db.delete(db.invoices)..where((s) => s.transactionId.equals(id))).go();
    final ownedAtts = await (db.select(db.attachments)..where((a) => a.ownerId.equals(id))).get();
    await (db.delete(db.attachments)..where((a) => a.ownerId.equals(id))).go();
    for (final a in ownedAtts) {
      await attachments?.purgeFileIfUnused(a.localPath);
    }
    await (db.delete(db.embeddings)
          ..where((e) => e.entityType.equals('transaction') & e.entityId.equals(id)))
        .go();
    await (db.delete(db.aiAuditLogs)
          ..where((a) => a.entityType.equals('transaction') & a.entityId.equals(id)))
        .go();
    await (db.delete(db.transactions)..where((t) => t.id.equals(id))).go();
  }
}
