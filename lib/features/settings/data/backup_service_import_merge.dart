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

      // 重要附件（文件明文随加密备份打包，恢复时用本机设备密钥重新加密落盘）
      final attFiles = (decoded['attachment_files'] as Map?)?.cast<String, dynamic>() ?? const {};
      for (final j in rows('attachments')) {
        final ownerType = j['ownerType'] as String?;
        final ownerId = txnMap[(j['ownerId'] as num?)?.toInt()];
        if (ownerId == null || ownerType == null || (ownerType != 'invoice' && ownerType != 'insurance')) continue;
        final name = BackupService._safeName(j['fileName'] as String? ?? 'attachment');
        final mime = (j['mime'] as String? ?? '').toLowerCase();
        var sha = j['sha256'] as String? ?? '';
        var localPath = j['localPath'] as String? ?? '';
        var size = (j['sizeBytes'] as num?)?.toInt() ?? 0;
        final encoded = attFiles[localPath];
        if (encoded is String && encoded.isNotEmpty) {
          try {
            final plain = Uint8List.fromList(base64Decode(encoded));
            if (sha.isEmpty) sha = crypto.sha256.convert(plain).toString();
            if (size <= 0) size = plain.length;
            localPath = await attachments.persistPlainBytes(plain: plain, sha: sha, mime: mime, fileName: name);
          } catch (_) {}
        }
        await db.into(db.attachments).insert(AttachmentsCompanion.insert(
              ownerType: ownerType,
              ownerId: ownerId,
              sha256: sha,
              fileName: name,
              mime: mime,
              sizeBytes: Value(size),
              localPath: localPath,
              deletedAt: Value((j['deletedAt'] as num?)?.toInt()),
              createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
              updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
            ));
      }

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

      // 预算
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
        final id = await db.into(db.journals).insert(JournalsCompanion.insert(
              localDate: j['localDate'] as String,
              content: j['content'] as String,
              mood: Value(j['mood'] as String?),
              energy: Value(j['energy'] as int?),
              tagsJson: Value(j['tagsJson'] as String? ?? '[]'),
              source: Value(j['source'] as String? ?? 'manual'),
              aiGenerated: Value(j['aiGenerated'] as bool? ?? false),
              createdAt: j['createdAt'] as int,
              updatedAt: j['updatedAt'] as int,
              deletedAt: Value(j['deletedAt'] as int?),
            ));
        journalMap[j['id'] as int] = id;
      }

      // 食物库 / 饮食 / 运动（v3；旧备份缺表按空处理）
      for (final j in rows('foods')) {
        final id = await db.into(db.foods).insert(FoodsCompanion.insert(
              name: j['name'] as String,
              brand: Value(j['brand'] as String?),
              kcalPer100g: Value(BackupService._optDouble(j['kcalPer100g'])),
              proteinPer100g: Value(BackupService._optDouble(j['proteinPer100g'])),
              carbsPer100g: Value(BackupService._optDouble(j['carbsPer100g'])),
              fatPer100g: Value(BackupService._optDouble(j['fatPer100g'])),
              servingLabel: Value(j['servingLabel'] as String?),
              servingGrams: Value(BackupService._optDouble(j['servingGrams'])),
              deletedAt: Value(j['deletedAt'] as int?),
              createdAt: j['createdAt'] as int,
              updatedAt: j['updatedAt'] as int,
            ));
        foodMap[j['id'] as int] = id;
      }
      for (final j in rows('diet_logs')) {
        final oldFood = j['foodId'] as int?;
        final id = await db.into(db.dietLogs).insert(DietLogsCompanion.insert(
              localDate: j['localDate'] as String,
              mealType: j['mealType'] as String,
              foodId: Value(oldFood == null ? null : foodMap[oldFood]),
              foodName: j['foodName'] as String,
              amountGrams: Value(BackupService._optDouble(j['amountGrams'])),
              kcal: Value(BackupService._optDouble(j['kcal'])),
              proteinG: Value(BackupService._optDouble(j['proteinG'])),
              carbsG: Value(BackupService._optDouble(j['carbsG'])),
              fatG: Value(BackupService._optDouble(j['fatG'])),
              note: Value(j['note'] as String?),
              tagsJson: Value(j['tagsJson'] as String? ?? '[]'),
              source: Value(j['source'] as String? ?? 'manual'),
              aiGenerated: Value(j['aiGenerated'] as bool? ?? false),
              deletedAt: Value(j['deletedAt'] as int?),
              createdAt: j['createdAt'] as int,
              updatedAt: j['updatedAt'] as int,
            ));
        dietMap[j['id'] as int] = id;
      }
      for (final j in rows('exercise_logs')) {
        final id = await db.into(db.exerciseLogs).insert(ExerciseLogsCompanion.insert(
              localDate: j['localDate'] as String,
              activityName: j['activityName'] as String,
              category: Value(j['category'] as String?),
              durationMin: j['durationMin'] as int,
              met: Value(BackupService._optDouble(j['met'])),
              caloriesBurned: Value(BackupService._optDouble(j['caloriesBurned'])),
              distanceKm: Value(BackupService._optDouble(j['distanceKm'])),
              note: Value(j['note'] as String?),
              tagsJson: Value(j['tagsJson'] as String? ?? '[]'),
              source: Value(j['source'] as String? ?? 'manual'),
              aiGenerated: Value(j['aiGenerated'] as bool? ?? false),
              deletedAt: Value(j['deletedAt'] as int?),
              createdAt: j['createdAt'] as int,
              updatedAt: j['updatedAt'] as int,
            ));
        exerciseMap[j['id'] as int] = id;
      }

      // 待办子任务
      for (final j in rows('todo_subtasks')) {
        final todo = todoMap[j['todoId'] as int];
        if (todo == null) continue;
        await db.into(db.todoSubtasks).insert(TodoSubtasksCompanion.insert(
              todoId: todo,
              title: j['title'] as String,
              done: Value(j['done'] as bool? ?? false),
              sortOrder: Value(j['sortOrder'] as int? ?? 0),
              createdAt: j['createdAt'] as int,
              updatedAt: j['updatedAt'] as int,
              deletedAt: Value(j['deletedAt'] as int?),
            ));
      }

      // 标签字典
      for (final j in rows('tags')) {
        await db.into(db.tags).insert(TagsCompanion.insert(name: j['name'] as String),
            mode: InsertMode.insertOrIgnore);
      }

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

      // 审计
      for (final j in rows('ai_audit_logs')) {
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
          case 'credit_card':
            newId = cardMap[oldId];
          case 'credit_card_bill':
            newId = billMap[oldId];
          case 'budget':
            newId = oldId;
        }
        if (newId == null) continue;
        await db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
              actor: j['actor'] as String,
              action: j['action'] as String,
              entityType: type,
              entityId: newId,
              beforeJson: Value(j['beforeJson'] as String?),
              afterJson: Value(j['afterJson'] as String?),
              createdAt: j['createdAt'] as int,
            ));
      }

      // 同步状态
      for (final j in rows('sync_state')) {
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
          case 'credit_card':
            newId = cardMap[oldId];
          case 'credit_card_bill':
            newId = billMap[oldId];
          case 'budget':
            newId = oldId;
        }
        if (newId == null) continue;
        await db.into(db.syncStates).insert(SyncStatesCompanion.insert(
              entityType: type,
              entityId: newId,
              version: j['version'] as int,
              updatedAt: j['updatedAt'] as int,
              tombstoneAckAt: Value(j['tombstoneAckAt'] as int?),
            ));
      }

      return '恢复完成：${txnMap.length} 条流水、${cardMap.length} 张卡、${billMap.length} 张账单、${todoMap.length} 条待办、${journalMap.length} 篇日记'
          '${dangling > 0 ? '；$dangling 条关联无法映射已置空并告警' : ''}';
    });
    return report;
  }
}
