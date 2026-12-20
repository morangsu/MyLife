part of 'backup_service.dart';

/// 备份导入映射：分类/卡/交易/附属/账单回填/预算/待办/日记/健康/标签/向量阶段（从 mappers 拆出）。
Future<void> importBudgetsPhase(AppDatabase db, List<Map<String, dynamic>> Function(String) rows, Map<int, int> catMap) async {
for (final j in rows('budgets')) {
  final oldCat = j['categoryId'] as int? ?? 0;
  final cat = oldCat == 0 ? 0 : (catMap[oldCat] ?? 0);
  await db.into(db.budgets).insert(BudgetsCompanion.insert(
        month: j['month'] as String,
        categoryId: Value(cat),
        limitCents: j['limitCents'] as int,
        createdAt: j['createdAt'] as int,
        updatedAt: j['updatedAt'] as int,
      ));
}
for (final j in rows('budget_alerts')) {
  final oldCat = j['categoryId'] as int? ?? 0;
  final cat = oldCat == 0 ? 0 : (catMap[oldCat] ?? 0);
  await db.into(db.budgetAlerts).insert(BudgetAlertsCompanion.insert(
        month: j['month'] as String,
        categoryId: Value(cat),
        nearNotified: Value(j['nearNotified'] as int?),
        overNotified: Value(j['overNotified'] as int?),
      ));
}
}

/// 备份导入：标签字典阶段。
Future<void> importTagsPhase(AppDatabase db, List<Map<String, dynamic>> Function(String) rows) async {
for (final j in rows('tags')) {
  await db.into(db.tags).insert(TagsCompanion.insert(name: j['name'] as String),
      mode: InsertMode.insertOrIgnore);
}
}

/// 备份导入：分类（两遍 parentId）与信用卡阶段。
Future<void> importCategoriesAndCardsPhase(
  AppDatabase db,
  List<Map<String, dynamic>> Function(String) rows,
  Map<int, int> catMap,
  Map<int, int> cardMap,
) async {
// categories（parent_id 留到第二遍）
for (final j in rows('categories')) {
  final id = await db.into(db.categories).insert(CategoriesCompanion.insert(
        name: j['name'] as String,
        color: Value(j['color'] as String?),
        archivedAt: Value(j['archivedAt'] as int?),
      ));
  catMap[j['id'] as int] = id;
}
for (final j in rows('categories')) {
  final parent = j['parentId'] as int?;
  if (parent != null && catMap[parent] != null) {
    await (db.update(db.categories)..where((c) => c.id.equals(catMap[j['id'] as int]!)))
        .write(CategoriesCompanion(parentId: Value(catMap[parent])));
  }
}

// credit_cards
for (final j in rows('credit_cards')) {
  final id = await db.into(db.creditCards).insert(CreditCardsCompanion.insert(
        bankName: j['bankName'] as String,
        cardNickname: Value(j['cardNickname'] as String?),
        last4: Value(j['last4'] as String?),
        billingDay: j['billingDay'] as int,
        dueDay: j['dueDay'] as int,
        creditLimitCents: Value(j['creditLimitCents'] as int?),
        remindDays: Value(j['remindDays'] as int? ?? 3),
        remindEnabled: Value(j['remindEnabled'] as bool? ?? true),
        status: Value(j['status'] as String? ?? 'active'),
        deletedAt: Value(j['deletedAt'] as int?),
        createdAt: j['createdAt'] as int,
        updatedAt: j['updatedAt'] as int,
      ));
  cardMap[j['id'] as int] = id;
}
}

/// 备份导入：交易（关联列先置 NULL）与交易附属表阶段。
Future<void> importTransactionsAndExtrasPhase(
  AppDatabase db,
  List<Map<String, dynamic>> Function(String) rows,
  Map<int, int> catMap,
  Map<int, int> txnMap,
) async {
// transactions（关联列置 NULL）
for (final j in rows('transactions')) {
  final oldCat = j['categoryId'] as int?;
  final id = await db.into(db.transactions).insert(TransactionsCompanion.insert(
        kind: j['kind'] as String,
        subtype: Value(j['subtype'] as String? ?? 'plain'),
        amountCents: j['amountCents'] as int,
        currency: Value(j['currency'] as String? ?? 'CNY'),
        categoryId: Value(oldCat != null ? catMap[oldCat] : null),
        tagsJson: Value(j['tagsJson'] as String? ?? '[]'),
        note: Value(j['note'] as String?),
        occurredAt: j['occurredAt'] as int,
        localDate: j['localDate'] as String,
        source: Value(j['source'] as String? ?? 'manual'),
        aiGenerated: Value(j['aiGenerated'] as bool? ?? false),
        deletedAt: Value(j['deletedAt'] as int?),
        createdAt: j['createdAt'] as int,
        updatedAt: j['updatedAt'] as int,
      ));
  txnMap[j['id'] as int] = id;
}

// 附属表
for (final j in rows('repayable_items')) {
  final txn = txnMap[j['transactionId'] as int];
  if (txn == null) continue;
  await db.into(db.repayableItems).insert(RepayableItemsCompanion.insert(
        transactionId: Value(txn),
        amortizeMode: j['amortizeMode'] as String,
        expectedUses: Value(j['expectedUses'] as int?),
        expectedMonths: Value(j['expectedMonths'] as int?),
        startDate: j['startDate'] as String,
        status: Value(j['status'] as String? ?? 'active'),
      ));
}
for (final j in rows('usage_logs')) {
  final txn = txnMap[j['transactionId'] as int];
  if (txn == null) continue;
  await db.into(db.usageLogs).insert(UsageLogsCompanion.insert(
        transactionId: txn,
        usedAt: j['usedAt'] as int,
        note: Value(j['note'] as String?),
      ));
}
for (final j in rows('subscriptions')) {
  final txn = txnMap[j['transactionId'] as int];
  if (txn == null) continue;
  await db.into(db.subscriptions).insert(SubscriptionsCompanion.insert(
        transactionId: Value(txn),
        billingCycle: j['billingCycle'] as String,
        nextBillingAt: Value(j['nextBillingAt'] as int?),
        autoRenew: Value(j['autoRenew'] as bool? ?? true),
        remindSentAt: Value(j['remindSentAt'] as int?),
        status: Value(j['status'] as String? ?? 'active'),
      ));
}
for (final j in rows('insurances')) {
  final txn = txnMap[j['transactionId'] as int];
  if (txn == null) continue;
  await db.into(db.insurances).insert(InsurancesCompanion.insert(
        transactionId: Value(txn),
        policyNo: Value(j['policyNo'] as String?),
        insurer: Value(j['insurer'] as String?),
        coverageAmountCents: Value(j['coverageAmountCents'] as int?),
        coverageStart: Value(j['coverageStart'] as String?),
        coverageEnd: Value(j['coverageEnd'] as String?),
      ));
}
for (final j in rows('invoices')) {
  final txn = txnMap[j['transactionId'] as int];
  if (txn == null) continue;
  await db.into(db.invoices).insert(InvoicesCompanion.insert(
        transactionId: Value(txn),
        invoiceNo: Value(j['invoiceNo'] as String?),
        seller: Value(j['seller'] as String?),
        buyer: Value(j['buyer'] as String?),
        taxAmountCents: Value(j['taxAmountCents'] as int?),
        imagePath: Value(j['imagePath'] as String?),
        imageSha256: Value(j['imageSha256'] as String?),
      ));
}
}

/// 备份导入：账单导入与第二遍关联列回填（退款/还款关联）。
