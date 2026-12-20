part of 'backup_service.dart';

/// 备份合并：交易附属与卡/交易/账单阶段（从 merge_phases 拆出）。
Future<int> mergeTransactionExtras(
  AppDatabase db,
  Map<int, int> txnMap,
  List<RepayableItem> tRepays,
  List<UsageLog> tUsages,
  List<Subscription> tSubs,
  List<Insurance> tIns,
  List<Invoice> tInvs,
) async {
  var addedInvoices = 0;
  final existingRepay = {for (final r in await db.select(db.repayableItems).get()) r.transactionId};
  for (final r in tRepays) {
    final txn = txnMap[r.transactionId];
    if (txn == null || existingRepay.contains(txn)) continue;
    await db.into(db.repayableItems).insert(RepayableItemsCompanion.insert(
          transactionId: Value(txn),
          amortizeMode: r.amortizeMode,
          expectedUses: Value(r.expectedUses),
          expectedMonths: Value(r.expectedMonths),
          startDate: r.startDate,
          status: Value(r.status),
        ));
    existingRepay.add(txn);
  }
  final existingUsage = {for (final u in await db.select(db.usageLogs).get()) '${u.transactionId}|${u.usedAt}'};
  for (final u in tUsages) {
    final txn = txnMap[u.transactionId];
    if (txn == null) continue;
    final k = '$txn|${u.usedAt}';
    if (existingUsage.contains(k)) continue;
    await db.into(db.usageLogs).insert(UsageLogsCompanion.insert(transactionId: txn, usedAt: u.usedAt, note: Value(u.note)));
    existingUsage.add(k);
  }
  final existingSubs = {for (final s in await db.select(db.subscriptions).get()) s.transactionId};
  for (final s in tSubs) {
    final txn = txnMap[s.transactionId];
    if (txn == null || existingSubs.contains(txn)) continue;
    await db.into(db.subscriptions).insert(SubscriptionsCompanion.insert(
          transactionId: Value(txn),
          billingCycle: s.billingCycle,
          nextBillingAt: Value(s.nextBillingAt),
          autoRenew: Value(s.autoRenew),
          remindSentAt: Value(s.remindSentAt),
          status: Value(s.status),
        ));
    existingSubs.add(txn);
  }
  final existingIns = {for (final s in await db.select(db.insurances).get()) s.transactionId};
  for (final s in tIns) {
    final txn = txnMap[s.transactionId];
    if (txn == null || existingIns.contains(txn)) continue;
    await db.into(db.insurances).insert(InsurancesCompanion.insert(
          transactionId: Value(txn),
          policyNo: Value(s.policyNo),
          insurer: Value(s.insurer),
          coverageAmountCents: Value(s.coverageAmountCents),
          coverageStart: Value(s.coverageStart),
          coverageEnd: Value(s.coverageEnd),
        ));
    existingIns.add(txn);
  }
  final existingInv = {for (final i in await db.select(db.invoices).get()) i.transactionId};
  for (final i in tInvs) {
    final txn = txnMap[i.transactionId];
    if (txn == null || existingInv.contains(txn)) continue;
    await db.into(db.invoices).insert(InvoicesCompanion.insert(
          transactionId: Value(txn),
          invoiceNo: Value(i.invoiceNo),
          seller: Value(i.seller),
          buyer: Value(i.buyer),
          taxAmountCents: Value(i.taxAmountCents),
          imagePath: Value(i.imagePath),
          imageSha256: Value(i.imageSha256),
        ));
    existingInv.add(txn);
    addedInvoices++;
  }
  return addedInvoices;
}

Future<({int addedCards, int skippedTxns, int addedTxns, int addedBills, Map<int, int> txnMap})> mergeCardsTransactionsBills(
  AppDatabase db,
  Map<int, int> catMap,
  List<dynamic> tCards,
  List<dynamic> tTxns,
  List<dynamic> tBills,
) async {
  var addedCards = 0, skippedTxns = 0, addedTxns = 0, addedBills = 0;
  final existingCards = await db.select(db.creditCards).get();
  final cardMap = <int, int>{};
  for (final c in tCards) {
    CreditCard? hit;
    for (final e in existingCards) {
      if (e.bankName == c.bankName &&
          (e.last4 ?? '') == (c.last4 ?? '') &&
          (e.cardNickname ?? '') == (c.cardNickname ?? '') &&
          (e.deletedAt != null) == (c.deletedAt != null)) {
        hit = e;
        break;
      }
    }
    if (hit != null) {
      cardMap[c.id] = hit.id;
    } else {
      final id = await db.into(db.creditCards).insert(CreditCardsCompanion.insert(
            bankName: c.bankName,
            cardNickname: Value(c.cardNickname),
            last4: Value(c.last4),
            billingDay: c.billingDay,
            dueDay: c.dueDay,
            creditLimitCents: Value(c.creditLimitCents),
            remindDays: Value(c.remindDays),
            remindEnabled: Value(c.remindEnabled),
            status: Value(c.status),
            deletedAt: Value(c.deletedAt),
            createdAt: c.createdAt,
            updatedAt: c.updatedAt,
          ));
      cardMap[c.id] = id;
      addedCards++;
    }
  }
  final existingTxns = await db.select(db.transactions).get();
  final txnByKey = <String, int>{};
  for (final t in existingTxns) {
    txnByKey[BackupService._txnKey(t.occurredAt, t.kind, t.amountCents, t.localDate, t.note, t.deletedAt != null)] = t.id;
  }
  final txnMap = <int, int>{};
  for (final t in tTxns) {
    final key = BackupService._txnKey(t.occurredAt, t.kind, t.amountCents, t.localDate, t.note, t.deletedAt != null);
    final hit = txnByKey[key];
    if (hit != null) {
      txnMap[t.id] = hit;
      skippedTxns++;
      continue;
    }
    final cat = t.categoryId != null ? catMap[t.categoryId!] : null;
    final id = await db.into(db.transactions).insert(TransactionsCompanion.insert(
          kind: t.kind,
          subtype: Value(t.subtype),
          amountCents: t.amountCents,
          currency: Value(t.currency),
          categoryId: Value(cat),
          tagsJson: Value(t.tagsJson),
          note: Value(t.note),
          occurredAt: t.occurredAt,
          localDate: t.localDate,
          source: Value(t.source),
          aiGenerated: Value(t.aiGenerated),
          deletedAt: Value(t.deletedAt),
          createdAt: t.createdAt,
          updatedAt: t.updatedAt,
        ));
    txnMap[t.id] = id;
    txnByKey[key] = id;
    addedTxns++;
  }
  final existingBills = await db.select(db.creditCardBills).get();
  final billKey = <String, int>{};
  for (final b in existingBills) {
    billKey['${b.cardId}|${b.statementMonth}'] = b.id;
  }
  final billMap = <int, int>{};
  for (final b in tBills) {
    final card = cardMap[b.cardId];
    if (card == null) continue;
    final key = '$card|${b.statementMonth}';
    final hit = billKey[key];
    if (hit != null) {
      billMap[b.id] = hit;
      continue;
    }
    final id = await db.into(db.creditCardBills).insert(CreditCardBillsCompanion.insert(
          cardId: card,
          statementMonth: b.statementMonth,
          statementAmountCents: Value(b.statementAmountCents),
          dueDate: b.dueDate,
          minPaymentCents: Value(b.minPaymentCents),
          status: Value(b.status),
          remindSentAt: Value(b.remindSentAt),
          deletedAt: Value(b.deletedAt),
          createdAt: b.createdAt,
          updatedAt: b.updatedAt,
        ));
    billMap[b.id] = id;
    billKey[key] = id;
    addedBills++;
  }
  for (final t in tTxns) {
    final mapped = txnMap[t.id];
    if (mapped == null) continue;
    final refund = t.refundOfId != null ? txnMap[t.refundOfId!] : null;
    final bill = t.creditCardBillId != null ? billMap[t.creditCardBillId!] : null;
    if (refund != null || bill != null) {
      await (db.update(db.transactions)..where((x) => x.id.equals(mapped))).write(TransactionsCompanion(
        refundOfId: Value(refund),
        creditCardBillId: Value(bill),
      ));
    }
  }
  for (final b in tBills) {
    final mapped = billMap[b.id];
    if (mapped == null) continue;
    final rep = b.repaymentTxnId != null ? txnMap[b.repaymentTxnId!] : null;
    if (rep != null) {
      await (db.update(db.creditCardBills)..where((x) => x.id.equals(mapped)))
          .write(CreditCardBillsCompanion(repaymentTxnId: Value(rep)));
    }
  }
  return (addedCards: addedCards, skippedTxns: skippedTxns, addedTxns: addedTxns, addedBills: addedBills, txnMap: txnMap);
}
