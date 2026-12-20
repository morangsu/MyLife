part of 'ledger_repository.dart';

/// 账目仓库：交易创建与更新（从主文件拆出）。
extension LedgerRepositoryTransactions on LedgerRepository {
  Future<int> createTransactionImpl({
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
  Future<void> updateTransactionImpl({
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
}
