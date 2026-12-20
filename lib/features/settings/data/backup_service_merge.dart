part of 'backup_service.dart';

/// 备份合并恢复实现；从 import/merge 文件中拆出。
extension BackupMergeOps on BackupService {
  Future<String> mergeBackupImpl(File file, {String? password, Uint8List? key}) async {
    final tempDb = AppDatabase.memory();
    final tempAttDir = await Directory.systemTemp.createTemp('mylife_merge_att_');
    final tempAtt = AttachmentService(db: tempDb, clock: clock, mediaCipher: attachments.mediaCipher, docsDirProvider: () async => tempAttDir);
    try {
      final tempSvc = BackupService(tempDb, clock, attachments: tempAtt);
      await tempSvc.importBackup(file, password: password, key: key);
      final tCats = await tempDb.select(tempDb.categories).get();
      final tCards = await tempDb.select(tempDb.creditCards).get();
      final tTxns = await tempDb.select(tempDb.transactions).get();
      final tRepays = await tempDb.select(tempDb.repayableItems).get();
      final tUsages = await tempDb.select(tempDb.usageLogs).get();
      final tSubs = await tempDb.select(tempDb.subscriptions).get();
      final tIns = await tempDb.select(tempDb.insurances).get();
      final tInvs = await tempDb.select(tempDb.invoices).get();
      final tBills = await tempDb.select(tempDb.creditCardBills).get();
      final tBudgets = await tempDb.select(tempDb.budgets).get();
      final tTodos = await tempDb.select(tempDb.todos).get();
      final tSubtasks = await tempDb.select(tempDb.todoSubtasks).get();
      final tJournals = await tempDb.select(tempDb.journals).get();
      final tTags = await tempDb.select(tempDb.tags).get();
      final tFoods = await tempDb.select(tempDb.foods).get();
      final tDiet = await tempDb.select(tempDb.dietLogs).get();
      final tExercise = await tempDb.select(tempDb.exerciseLogs).get();
      final tAtts = await tempDb.select(tempDb.attachments).get();
      var addedTxns = 0, skippedTxns = 0, addedCards = 0, addedJournals = 0, skippedJournals = 0;
      var addedTodos = 0, skippedTodos = 0, addedSubtasks = 0, addedBudgets = 0, skippedBudgets = 0;
      var addedInvoices = 0, addedBills = 0;
      var addedFoods = 0, skippedFoods = 0, addedDiet = 0, skippedDiet = 0, addedExercise = 0, skippedExercise = 0;
      var addedAttachments = 0;
      await db.transaction(() async {
        final catMap = <int, int>{};
        await mergeCategories(db, tCats, catMap);
        await mergeTags(db, tTags);

        final mt = await mergeCardsTransactionsBills(db, catMap, tCards, tTxns, tBills);
        addedCards += mt.addedCards;
        skippedTxns += mt.skippedTxns;
        addedTxns += mt.addedTxns;
        addedBills += mt.addedBills;
        final txnMap = mt.txnMap;
        addedInvoices += await mergeTransactionExtras(db, txnMap, tRepays, tUsages, tSubs, tIns, tInvs);

        final ab = await mergeAttachmentsBudgets(db, attachments, tempAtt, tAtts, tBudgets, txnMap, catMap);
        addedAttachments += ab.addedAttachments;
        addedBudgets += ab.addedBudgets;
        skippedBudgets += ab.skippedBudgets;
        final tj = await mergeTodoJournalData(db, tTodos, tSubtasks, tJournals);
        addedTodos += tj.addedTodos;
        skippedTodos += tj.skippedTodos;
        addedSubtasks += tj.addedSubtasks;
        addedJournals += tj.addedJournals;
        skippedJournals += tj.skippedJournals;
        // 健康：食物库 / 饮食 / 运动（按内容去重，不覆盖本地已有）
        final health = await mergeHealthData(db, tFoods, tDiet, tExercise);
        addedFoods += health.addedFoods;
        skippedFoods += health.skippedFoods;
        addedDiet += health.addedDiet;
        skippedDiet += health.skippedDiet;
        addedExercise += health.addedExercise;
        skippedExercise += health.skippedExercise;
      });
      return '合并完成：新增 $addedTxns 条流水（跳过重复 $skippedTxns）、$addedCards 张卡、$addedJournals 篇日记（跳过同日期 $skippedJournals）、'
          '$addedTodos 条待办（跳过重复 $skippedTodos）、$addedSubtasks 条子任务、$addedBudgets 条预算（跳过 $skippedBudgets）、'
          '$addedInvoices 条发票、$addedBills 张账单、$addedFoods 种食物（跳过 $skippedFoods）、$addedDiet 条饮食（跳过 $skippedDiet）、$addedExercise 条运动（跳过 $skippedExercise）、$addedAttachments 个附件；'
          '未导入向量/AI 审计/同步状态（可在语义索引页重建索引）';
    } finally {
      await tempDb.close();
      try {
        if (await tempAttDir.exists()) await tempAttDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}
