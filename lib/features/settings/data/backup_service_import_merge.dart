part of 'backup_service.dart';

/// 备份导入（两阶段恢复）实现；从 import/merge 文件中再拆出。
extension BackupImportMergeOps on BackupService {
  Future<String> importBackupImpl(File file, {String? password, Uint8List? key}) async {
    final bytes = await file.readAsBytes();
    // 解密 + 解压 + JSON 解析全部在后台 isolate；主 isolate 只做 DB 恢复
    final decoded = await decodeBackupInIsolate(bytes, password: password, key: key);
    final version = decoded['schema_version'];
    if (version == null) {
      // 缺失按 v1（最早基线）尝试
    } else if (version is! int) {
      throw const FormatException('schema_version 非法');
    } else if (version > BackupService.schemaVersion) {
      throw FormatException('备份版本 $version 高于当前支持版本 ${BackupService.schemaVersion}，请升级 App');
    }
    // v1（旧备份）可读：缺失的新字段（imageSha256/repeatRule/mood/energy/todo_subtasks）按默认/null 处理。
    final tables = decoded['tables'];
    if (tables is! Map<String, dynamic>) throw const FormatException('备份缺少 tables');

    List<Map<String, dynamic>> rows(String name) {
      final list = tables[name];
      if (list is! List) return const [];
      return [for (final e in list) (e as Map).cast<String, dynamic>()];
    }

    final report = await db.transaction(() async {
      // 清空本地（先断开循环引用）
      await db.customStatement('UPDATE transactions SET refund_of_id = NULL, credit_card_bill_id = NULL');
      await db.customStatement('UPDATE credit_card_bills SET repayment_txn_id = NULL');
      await db.customStatement('UPDATE categories SET parent_id = NULL');
      for (final t in [
        'embeddings',
        'ai_audit_logs',
        'sync_states',
        'usage_logs',
        'repayable_items',
        'subscriptions',
        'insurances',
        'invoices',
        'budget_alerts',
        'budgets',
        'todo_subtasks',
        'todos',
        'journals',
        'diet_logs',
        'exercise_logs',
        'attachments',
        'foods',
        'tags',
        'transactions',
        'credit_card_bills',
        'credit_cards',
        'categories',
      ]) {
        await db.customStatement('DELETE FROM $t');
      }

      final catMap = <int, int>{};
      final cardMap = <int, int>{};
      final txnMap = <int, int>{};
      final billMap = <int, int>{};
      final todoMap = <int, int>{};
      final journalMap = <int, int>{};
      final foodMap = <int, int>{};
      final dietMap = <int, int>{};
      final exerciseMap = <int, int>{};

      await importCategoriesAndCardsPhase(db, rows, catMap, cardMap);


      await importTransactionsAndExtrasPhase(db, rows, catMap, txnMap);


      // 重要附件（文件明文随加密备份打包，恢复时用本机设备密钥重新加密落盘）
      await importAttachmentsPhase(db, attachments, rows, decoded, txnMap);


      final dangling = await importBillsAndBackfillPhase(db, rows, txnMap, cardMap, billMap);


      await importBudgetsPhase(db, rows, catMap);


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

      await importTagsPhase(db, rows);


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

      await importAuditAndSyncStatePhase(db, rows, txnMap, todoMap, journalMap, dietMap, exerciseMap, cardMap, billMap);


      return '恢复完成：${txnMap.length} 条流水、${cardMap.length} 张卡、${billMap.length} 张账单、${todoMap.length} 条待办、${journalMap.length} 篇日记'
          '${dangling > 0 ? '；$dangling 条关联无法映射已置空并告警' : ''}';
    });
    return report;
  }
}
