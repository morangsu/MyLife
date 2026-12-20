part of 'backup_service.dart';

/// 备份导入映射：账单回填/待办日记健康/向量阶段（从 data mappers 再拆出）。
Future<int> importBillsAndBackfillPhase(
  AppDatabase db,
  List<Map<String, dynamic>> Function(String) rows,
  Map<int, int> txnMap,
  Map<int, int> cardMap,
  Map<int, int> billMap,
) async {
// credit_card_bills（repayment_txn_id 第二遍回填）
for (final j in rows('credit_card_bills')) {
  final card = cardMap[j['cardId'] as int];
  if (card == null) continue;
  final id = await db.into(db.creditCardBills).insert(CreditCardBillsCompanion.insert(
        cardId: card,
        statementMonth: j['statementMonth'] as String,
        statementAmountCents: Value(j['statementAmountCents'] as int?),
        dueDate: j['dueDate'] as String,
        minPaymentCents: Value(j['minPaymentCents'] as int?),
        status: Value(j['status'] as String? ?? 'pending'),
        remindSentAt: Value(j['remindSentAt'] as int?),
        deletedAt: Value(j['deletedAt'] as int?),
        createdAt: j['createdAt'] as int,
        updatedAt: j['updatedAt'] as int,
      ));
  billMap[j['id'] as int] = id;
}

// 第二遍：回填关联列
var dangling = 0;
for (final j in rows('transactions')) {
  final newId = txnMap[j['id'] as int]!;
  final oldRefund = j['refundOfId'] as int?;
  final oldBill = j['creditCardBillId'] as int?;
  final refundNew = oldRefund != null ? txnMap[oldRefund] : null;
  final billNew = oldBill != null ? billMap[oldBill] : null;
  if ((oldRefund != null && refundNew == null) || (oldBill != null && billNew == null)) dangling++;
  if (refundNew != null || billNew != null) {
    await (db.update(db.transactions)..where((t) => t.id.equals(newId))).write(
      TransactionsCompanion(
        refundOfId: Value(refundNew),
        creditCardBillId: Value(billNew),
      ),
    );
  }
}
for (final j in rows('credit_card_bills')) {
  final newId = billMap[j['id'] as int];
  final oldTxn = j['repaymentTxnId'] as int?;
  if (newId == null) continue;
  final newTxn = oldTxn != null ? txnMap[oldTxn] : null;
  if (oldTxn != null && newTxn == null) dangling++;
  if (newTxn != null) {
    await (db.update(db.creditCardBills)..where((b) => b.id.equals(newId)))
        .write(CreditCardBillsCompanion(repaymentTxnId: Value(newTxn)));
  }
}
  return dangling;
}

/// 备份导入：待办/日记/健康/待办子任务阶段（含去重与 ID 映射）。
Future<void> importTodosJournalsHealthPhase(
  AppDatabase db,
  List<Map<String, dynamic>> Function(String) rows,
  Map<int, int> todoMap,
  Map<int, int> journalMap,
  Map<int, int> foodMap,
  Map<int, int> dietMap,
  Map<int, int> exerciseMap,
) async {
// 待办
for (final j in rows('todos')) {
  final id = await db.into(db.todos).insert(TodosCompanion.insert(
        title: j['title'] as String,
        done: Value(j['done'] as bool? ?? false),
        dueAt: Value(j['dueAt'] as int?),
        reminded: Value(j['reminded'] as int?),
        tagsJson: Value(j['tagsJson'] as String? ?? '[]'),
        note: Value(j['note'] as String?),
        repeatRule: Value(j['repeatRule'] as String?),
        deletedAt: Value(j['deletedAt'] as int?),
        createdAt: j['createdAt'] as int,
        updatedAt: j['updatedAt'] as int,
      ));
  todoMap[j['id'] as int] = id;
}

// 日记
for (final j in rows('journals')) {
  journalMap[j['id'] as int] = await insertImportedJournal(db, j);
}

// 食物库 / 饮食 / 运动（v3；旧备份缺表按空处理）
await insertImportedHealth(db, rows, foodMap, dietMap, exerciseMap);

// 待办子任务
for (final j in rows('todo_subtasks')) {
  final todo = todoMap[j['todoId'] as int];
  if (todo == null) continue;
  await insertImportedTodoSubtask(db, j, todo);
}
}

/// 备份导入：向量阶段（实体 ID 按映射重写）。
Future<void> importEmbeddingsPhase(
  AppDatabase db,
  List<Map<String, dynamic>> Function(String) rows,
  Map<int, int> txnMap,
  Map<int, int> todoMap,
  Map<int, int> journalMap,
  Map<int, int> dietMap,
  Map<int, int> exerciseMap,
) async {
// 向量
for (final j in rows('embeddings')) {
  final type = j['entityType'] as String;
  final oldId = j['entityId'] as int;
  int? newId;
  switch (type) {
    case 'transaction':
      newId = txnMap[oldId];
    case 'todo':
      newId = todoMap[oldId];
    case 'journal':
      newId = journalMap[oldId];
    case 'diet':
      newId = dietMap[oldId];
    case 'exercise':
      newId = exerciseMap[oldId];
  }
  if (newId == null) continue;
  await db.into(db.embeddings).insert(EmbeddingsCompanion.insert(
        entityType: type,
        entityId: newId,
        chunkHash: j['chunkHash'] as String,
        chunkText: j['chunkText'] as String,
        embedding: Uint8List.fromList((j['embedding'] as List).cast<int>()),
        modelVersion: j['modelVersion'] as String,
        updatedAt: j['updatedAt'] as int,
      ));
}
}
