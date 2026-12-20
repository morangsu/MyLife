part of 'credit_repository.dart';

/// 信用卡仓库：卡片/账单写入、汇总、还款与状态重算（从主文件拆出）。
extension CreditRepositoryWrites on CreditRepository {
  Future<int> createCardImpl({
    required String bankName,
    String? nickname,
    String? last4,
    required int billingDay,
    required int dueDay,
    int? creditLimitCents,
    int remindDays = 3,
    bool remindEnabled = true,
  }) async {
    if (bankName.trim().isEmpty) throw ArgumentError(AppStrings.trData('发卡行不能为空'));
    if (billingDay < 1 || billingDay > 31 || dueDay < 1 || dueDay > 31) {
      throw ArgumentError(AppStrings.trData('账单日/还款日需在 1–31 之间'));
    }
    if (creditLimitCents != null) Money.cents(creditLimitCents);
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.into(db.creditCards).insert(CreditCardsCompanion.insert(
          bankName: bankName.trim(),
          cardNickname: Value(nickname?.trim()),
          last4: Value(last4?.trim()),
          billingDay: billingDay,
          dueDay: dueDay,
          creditLimitCents: Value(creditLimitCents),
          remindDays: Value(remindDays),
          remindEnabled: Value(remindEnabled),
          createdAt: nowMs,
          updatedAt: nowMs,
        ));
  }

  Future<void> updateCardImpl({
    required int id,
    String? bankName,
    String? nickname,
    String? last4,
    int? billingDay,
    int? dueDay,
    int? creditLimitCents,
    bool clearLimit = false,
    int? remindDays,
    bool? remindEnabled,
  }) async {
    if (billingDay != null && (billingDay < 1 || billingDay > 31)) {
      throw ArgumentError(AppStrings.trData('账单日需在 1–31 之间'));
    }
    if (dueDay != null && (dueDay < 1 || dueDay > 31)) {
      throw ArgumentError(AppStrings.trData('还款日需在 1–31 之间'));
    }
    await (db.update(db.creditCards)..where((c) => c.id.equals(id))).write(CreditCardsCompanion(
      bankName: bankName != null ? Value(bankName.trim()) : const Value.absent(),
      cardNickname: nickname != null ? Value(nickname.trim()) : const Value.absent(),
      last4: last4 != null ? Value(last4.trim()) : const Value.absent(),
      billingDay: billingDay != null ? Value(billingDay) : const Value.absent(),
      dueDay: dueDay != null ? Value(dueDay) : const Value.absent(),
      creditLimitCents: clearLimit
          ? const Value(null)
          : (creditLimitCents != null ? Value(creditLimitCents) : const Value.absent()),
      remindDays: remindDays != null ? Value(remindDays) : const Value.absent(),
      remindEnabled: remindEnabled != null ? Value(remindEnabled) : const Value.absent(),
      updatedAt: Value(clock.now().millisecondsSinceEpoch),
    ));
  }

  /// 删除卡片：软删除（30 天回收站）。

  Future<CreditCardSummary> cardSummaryImpl(int cardId) async {
    final bills = await (db.select(db.creditCardBills)
          ..where((b) => b.cardId.equals(cardId) & b.deletedAt.isNull()))
        .get();
    if (bills.isEmpty) {
      return const CreditCardSummary(billCount: 0, outstandingCents: 0, paidTotalCents: 0);
    }
    final sorted = [...bills]..sort((a, b) => b.statementMonth.compareTo(a.statementMonth));
    int? latest;
    var outstanding = 0;
    var paidAll = 0;
    for (final b in bills) {
      final paid = await paidTotal(b.id);
      paidAll += paid;
      if (b.statementAmountCents != null) {
        final rem = b.statementAmountCents! - paid;
        if (rem > 0) outstanding += rem;
      }
    }
    for (final b in sorted) {
      if (b.statementAmountCents != null) {
        latest = b.statementAmountCents;
        break;
      }
    }
    return CreditCardSummary(billCount: bills.length, latestStatementCents: latest, outstandingCents: outstanding, paidTotalCents: paidAll);
  }

  Future<CreditCardBill?> ensureBillForMonthImpl(int cardId, String month) async {
    final card = await getCard(cardId);
    if (card == null || card.deletedAt != null) throw StateError(AppStrings.trData('卡片不存在'));
    final existing = await (db.select(db.creditCardBills)
          ..where((b) =>
              b.cardId.equals(cardId) &
              b.statementMonth.equals(month) &
              b.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing != null) return existing;
    final parts = month.split('-');
    final year = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    final due = MonthDay.date(year, m, card.dueDay);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final id = await db.into(db.creditCardBills).insert(CreditCardBillsCompanion.insert(
          cardId: cardId,
          statementMonth: month,
          dueDate: localDate(due),
          createdAt: nowMs,
          updatedAt: nowMs,
        ));
    return getBill(id);
  }

  Future<int> createManualBillImpl({
    required int cardId,
    required String month,
    required String dueDate,
    int? amountCents,
    int? minPaymentCents,
  }) async {
    if (amountCents != null && amountCents <= 0) throw ArgumentError(AppStrings.trData('应还额必须大于 0'));
    if (minPaymentCents != null && minPaymentCents <= 0) throw ArgumentError(AppStrings.trData('最低还款必须大于 0'));
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.into(db.creditCardBills).insert(CreditCardBillsCompanion.insert(
          cardId: cardId,
          statementMonth: month,
          statementAmountCents: Value(amountCents),
          dueDate: dueDate,
          minPaymentCents: Value(minPaymentCents),
          createdAt: nowMs,
          updatedAt: nowMs,
        ));
  }

  /// 编辑账单金额（NULL 合法，拒 0/负；RFC-027）与到期日（改后重置 remind_sent_at）。
  Future<void> updateBillImpl({
    required int id,
    int? amountCents,
    bool clearAmount = false,
    int? minPaymentCents,
    bool clearMin = false,
    String? dueDate,
  }) async {
    if (amountCents != null && amountCents <= 0) throw ArgumentError(AppStrings.trData('应还额必须大于 0'));
    if (minPaymentCents != null && minPaymentCents <= 0) throw ArgumentError(AppStrings.trData('最低还款必须大于 0'));
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      final before = await getBill(id);
      if (before == null || before.deletedAt != null) throw StateError(AppStrings.trData('账单不存在'));
      final dueChanged = dueDate != null && dueDate != before.dueDate;
      await (db.update(db.creditCardBills)..where((b) => b.id.equals(id))).write(CreditCardBillsCompanion(
            statementAmountCents: clearAmount
                ? const Value(null)
                : (amountCents != null ? Value(amountCents) : const Value.absent()),
            minPaymentCents: clearMin
                ? const Value(null)
                : (minPaymentCents != null ? Value(minPaymentCents) : const Value.absent()),
            dueDate: dueDate != null ? Value(dueDate) : const Value.absent(),
            remindSentAt: dueChanged ? const Value(null) : const Value.absent(),
            updatedAt: Value(nowMs),
          ));
      await _recomputeBillStatus(id);
    });
  }

  /// 累计已还 = SUM(transactions.amount_cents) WHERE credit_card_bill_id=:billId AND subtype='credit_card_repayment' AND kind='transfer'。

  Future<int> payBillImpl({
    required int billId,
    required int amountCents,
    required DateTime occurredAt,
  }) async {
    Money.cents(amountCents);
    if (amountCents <= 0) throw ArgumentError(AppStrings.trData('还款金额必须大于 0'));
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final bill = await getBill(billId);
      if (bill == null || bill.deletedAt != null) throw StateError(AppStrings.trData('账单不存在'));
      final txnId = await db.into(db.transactions).insert(TransactionsCompanion.insert(
            kind: 'transfer',
            subtype: const Value('credit_card_repayment'),
            amountCents: amountCents,
            creditCardBillId: Value(billId),
            occurredAt: occurredAt.millisecondsSinceEpoch,
            localDate: localDate(occurredAt),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await (db.update(db.creditCardBills)..where((b) => b.id.equals(billId)))
          .write(CreditCardBillsCompanion(repaymentTxnId: Value(txnId), updatedAt: Value(nowMs)));
      await _recomputeBillStatus(billId);
      await db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
            actor: 'user',
            action: 'create',
            entityType: 'transaction',
            entityId: txnId,
            afterJson: Value('{"kind":"transfer","subtype":"credit_card_repayment","bill_id":$billId,"amount_cents":$amountCents}'),
            createdAt: nowMs,
          ));
      return txnId;
    });
  }

  /// 状态推导：应还额为 NULL 时跳过 paid 判定（RFC-027）。
  Future<void> recomputeBillStatusImpl(int billId) async {
    final bill = await getBill(billId);
    if (bill == null || bill.deletedAt != null) return;
    final paid = await paidTotal(billId);
    String status;
    final statement = bill.statementAmountCents;
    if (statement != null && paid >= statement) {
      status = 'paid';
    } else if (paid > 0) {
      status = 'partial';
    } else {
      final today = localDate(clock.now());
      status = bill.dueDate.compareTo(today) < 0 ? 'overdue' : 'pending';
    }
    if (status != bill.status) {
      await (db.update(db.creditCardBills)..where((b) => b.id.equals(billId)))
          .write(CreditCardBillsCompanion(status: Value(status), updatedAt: Value(clock.now().millisecondsSinceEpoch)));
    }
  }

  /// 逾期检查（catchUp）：due_date < 今天且 pending/partial → overdue。
}
