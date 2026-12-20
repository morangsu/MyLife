import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/app_strings.dart';
part 'credit_repository_helpers.dart';
part 'credit_repository_writes.dart';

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

  Future<int> createCard({required String bankName, String? nickname, String? last4, required int billingDay, required int dueDay, int? creditLimitCents, int remindDays = 3, bool remindEnabled = true}) => CreditRepositoryWrites(this).createCardImpl(bankName: bankName, nickname: nickname, last4: last4, billingDay: billingDay, dueDay: dueDay, creditLimitCents: creditLimitCents, remindDays: remindDays, remindEnabled: remindEnabled);
  Future<void> updateCard({required int id, String? bankName, String? nickname, String? last4, int? billingDay, int? dueDay, int? creditLimitCents, bool clearLimit = false, int? remindDays, bool? remindEnabled}) => CreditRepositoryWrites(this).updateCardImpl(id: id, bankName: bankName, nickname: nickname, last4: last4, billingDay: billingDay, dueDay: dueDay, creditLimitCents: creditLimitCents, clearLimit: clearLimit, remindDays: remindDays, remindEnabled: remindEnabled);
  Future<void> softDeleteCard(int id) => CreditRepositoryHelpers(this).softDeleteCardImpl(id);

  Stream<List<CreditCardBill>> watchBills(int cardId) => CreditRepositoryHelpers(this).watchBillsImpl(cardId);
  Future<CreditCardSummary> cardSummary(int cardId) => CreditRepositoryWrites(this).cardSummaryImpl(cardId);

  Future<CreditCardBill?> getBill(int id) => CreditRepositoryHelpers(this).getBillImpl(id);
  Future<CreditCardBill?> ensureBillForMonth(int cardId, String month) => CreditRepositoryWrites(this).ensureBillForMonthImpl(cardId, month);

  Future<int> createManualBill({required int cardId, required String month, required String dueDate, int? amountCents, int? minPaymentCents}) => CreditRepositoryWrites(this).createManualBillImpl(cardId: cardId, month: month, dueDate: dueDate, amountCents: amountCents, minPaymentCents: minPaymentCents);
  Future<void> updateBill({required int id, int? amountCents, bool clearAmount = false, int? minPaymentCents, bool clearMin = false, String? dueDate}) => CreditRepositoryWrites(this).updateBillImpl(id: id, amountCents: amountCents, clearAmount: clearAmount, minPaymentCents: minPaymentCents, clearMin: clearMin, dueDate: dueDate);
  Future<int> paidTotal(int billId) => CreditRepositoryHelpers(this).paidTotalImpl(billId);
  Future<int> payBill({required int billId, required int amountCents, required DateTime occurredAt}) => CreditRepositoryWrites(this).payBillImpl(billId: billId, amountCents: amountCents, occurredAt: occurredAt);
  Future<void> _recomputeBillStatus(int billId) => CreditRepositoryWrites(this).recomputeBillStatusImpl(billId);
  Future<void> checkOverdue() => CreditRepositoryHelpers(this).checkOverdueImpl();

  Future<void> softDeleteBill(int id) => CreditRepositoryHelpers(this).softDeleteBillImpl(id);
}
