import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
part 'credit_repository_helpers.dart';

/// 信用卡数据层（§6.7 / RFC-015 / RFC-022 / RFC-027）。
/// 消费记 expense；还款记 transfer（不计收支/预算）；账单金额可 NULL 待填。
/// 单张信用卡的账单摘要（只读聚合，不修改数据）。
class CreditCardSummary {
  final int billCount;
  final int? latestStatementCents;
  final int outstandingCents;
  final int paidTotalCents;
  const CreditCardSummary({required this.billCount, this.latestStatementCents, required this.outstandingCents, required this.paidTotalCents});
  bool get hasBills => billCount > 0;
}

class CreditRepository {
  final AppDatabase db;
  final Clock clock;

  CreditRepository(this.db, this.clock);

  // ---------- 卡片 ----------

  Stream<List<CreditCard>> watchCards() => CreditRepositoryHelpers(this).watchCardsImpl();
  Future<CreditCard?> getCard(int id) => CreditRepositoryHelpers(this).getCardImpl(id);

  Future<int> createCard({
    required String bankName,
    String? nickname,
    String? last4,
    required int billingDay,
    required int dueDay,
    int? creditLimitCents,
    int remindDays = 3,
    bool remindEnabled = true,
  }) async {
    if (bankName.trim().isEmpty) throw ArgumentError('发卡行不能为空');
    if (billingDay < 1 || billingDay > 31 || dueDay < 1 || dueDay > 31) {
      throw ArgumentError('账单日/还款日需在 1–31 之间');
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

  Future<void> updateCard({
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
      throw ArgumentError('账单日需在 1–31 之间');
    }
    if (dueDay != null && (dueDay < 1 || dueDay > 31)) {
      throw ArgumentError('还款日需在 1–31 之间');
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
  Future<void> softDeleteCard(int id) => CreditRepositoryHelpers(this).softDeleteCardImpl(id);

  Stream<List<CreditCardBill>> watchBills(int cardId) => CreditRepositoryHelpers(this).watchBillsImpl(cardId);
  Future<CreditCardSummary> cardSummary(int cardId) async {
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

  Future<CreditCardBill?> getBill(int id) => CreditRepositoryHelpers(this).getBillImpl(id);
  Future<CreditCardBill?> ensureBillForMonth(int cardId, String month) async {
    final card = await getCard(cardId);
    if (card == null || card.deletedAt != null) throw StateError('卡片不存在');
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

  Future<int> createManualBill({
    required int cardId,
    required String month,
    required String dueDate,
    int? amountCents,
    int? minPaymentCents,
  }) async {
    if (amountCents != null && amountCents <= 0) throw ArgumentError('应还额必须大于 0');
    if (minPaymentCents != null && minPaymentCents <= 0) throw ArgumentError('最低还款必须大于 0');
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
  Future<void> updateBill({
    required int id,
    int? amountCents,
    bool clearAmount = false,
    int? minPaymentCents,
    bool clearMin = false,
    String? dueDate,
  }) async {
    if (amountCents != null && amountCents <= 0) throw ArgumentError('应还额必须大于 0');
    if (minPaymentCents != null && minPaymentCents <= 0) throw ArgumentError('最低还款必须大于 0');
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      final before = await getBill(id);
      if (before == null || before.deletedAt != null) throw StateError('账单不存在');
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
  Future<int> paidTotal(int billId) => CreditRepositoryHelpers(this).paidTotalImpl(billId);
  Future<int> payBill({
    required int billId,
    required int amountCents,
    required DateTime occurredAt,
  }) async {
    Money.cents(amountCents);
    if (amountCents <= 0) throw ArgumentError('还款金额必须大于 0');
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final bill = await getBill(billId);
      if (bill == null || bill.deletedAt != null) throw StateError('账单不存在');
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
  Future<void> _recomputeBillStatus(int billId) async {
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
  Future<void> checkOverdue() => CreditRepositoryHelpers(this).checkOverdueImpl();

  Future<void> softDeleteBill(int id) => CreditRepositoryHelpers(this).softDeleteBillImpl(id);
}
