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
        final existingCats = await db.select(db.categories).get();
        final catByName = {for (final c in existingCats) c.name: c.id};
        final catMap = <int, int>{};
        for (final c in tCats) {
          final hit = catByName[c.name];
          if (hit != null) {
            catMap[c.id] = hit;
          } else {
            final id = await db.into(db.categories).insert(CategoriesCompanion.insert(
                  name: c.name,
                  color: Value(c.color),
                  archivedAt: Value(c.archivedAt),
                ));
            catByName[c.name] = id;
            catMap[c.id] = id;
          }
        }
        for (final c in tCats) {
          final parent = c.parentId != null ? catMap[c.parentId] : null;
          if (parent != null) {
            await (db.update(db.categories)..where((x) => x.id.equals(catMap[c.id]!)))
                .write(CategoriesCompanion(parentId: Value(parent)));
          }
        }
        for (final tag in tTags) {
          await db.into(db.tags).insert(TagsCompanion.insert(name: tag.name), mode: InsertMode.insertOrIgnore);
        }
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
        final existingAttByKey = <String>{};
        for (final a in await db.select(db.attachments).get()) {
          existingAttByKey.add('${a.ownerType}|${a.ownerId}|${a.sha256}|${a.fileName}');
        }
        for (final a in tAtts) {
          final ownerId = txnMap[a.ownerId];
          if (ownerId == null) continue;
          final k = '${a.ownerType}|$ownerId|${a.sha256}|${a.fileName}';
          if (existingAttByKey.contains(k)) continue;
          var localPath = a.localPath;
          final plain = await tempAtt.readPlainOrNull(a.localPath);
          if (plain != null) {
            localPath = await attachments.persistPlainBytes(plain: plain, sha: a.sha256, mime: a.mime, fileName: a.fileName);
          }
          await db.into(db.attachments).insert(AttachmentsCompanion.insert(
                ownerType: a.ownerType,
                ownerId: ownerId,
                sha256: a.sha256,
                fileName: a.fileName,
                mime: a.mime,
                sizeBytes: Value(a.sizeBytes),
                localPath: localPath,
                deletedAt: Value(a.deletedAt),
                createdAt: a.createdAt,
                updatedAt: a.updatedAt,
              ));
          existingAttByKey.add(k);
          addedAttachments++;
        }
        final existingBudgetKeys = {for (final b in await db.select(db.budgets).get()) '${b.month}|${b.categoryId}'};
        for (final b in tBudgets) {
          final cat = b.categoryId == 0 ? 0 : catMap[b.categoryId];
          if (cat == null) continue;
          final k = '${b.month}|$cat';
          if (existingBudgetKeys.contains(k)) {
            skippedBudgets++;
            continue;
          }
          await db.into(db.budgets).insert(BudgetsCompanion.insert(
                month: b.month,
                categoryId: Value(cat),
                limitCents: b.limitCents,
                createdAt: b.createdAt,
                updatedAt: b.updatedAt,
              ));
          existingBudgetKeys.add(k);
          addedBudgets++;
        }
        final existingTodos = await db.select(db.todos).get();
        final todoByKey = <String, int>{};
        for (final t in existingTodos) {
          todoByKey['${t.createdAt}|${t.title}|${t.dueAt ?? ''}|${t.deletedAt != null ? 1 : 0}'] = t.id;
        }
        final todoMap = <int, int>{};
        for (final t in tTodos) {
          final k = '${t.createdAt}|${t.title}|${t.dueAt ?? ''}|${t.deletedAt != null ? 1 : 0}';
          final hit = todoByKey[k];
          if (hit != null) {
            todoMap[t.id] = hit;
            skippedTodos++;
            continue;
          }
          final id = await db.into(db.todos).insert(TodosCompanion.insert(
                title: t.title,
                done: Value(t.done),
                dueAt: Value(t.dueAt),
                reminded: Value(t.reminded),
                tagsJson: Value(t.tagsJson),
                note: Value(t.note),
                repeatRule: Value(t.repeatRule),
                deletedAt: Value(t.deletedAt),
                createdAt: t.createdAt,
                updatedAt: t.updatedAt,
              ));
          todoMap[t.id] = id;
          todoByKey[k] = id;
          addedTodos++;
        }
        final existingSubtasks = await db.select(db.todoSubtasks).get();
        final subKeys = {for (final s in existingSubtasks) '${s.todoId}|${s.title}|${s.createdAt}'};
        for (final s in tSubtasks) {
          final parent = todoMap[s.todoId];
          if (parent == null) continue;
          final k = '$parent|${s.title}|${s.createdAt}';
          if (subKeys.contains(k)) continue;
          await db.into(db.todoSubtasks).insert(TodoSubtasksCompanion.insert(
                todoId: parent,
                title: s.title,
                done: Value(s.done),
                sortOrder: Value(s.sortOrder),
                createdAt: s.createdAt,
                updatedAt: s.updatedAt,
                deletedAt: Value(s.deletedAt),
              ));
          subKeys.add(k);
          addedSubtasks++;
        }
        final existingJournalDates = {for (final j in await db.select(db.journals).get()) j.localDate};
        for (final j in tJournals) {
          if (existingJournalDates.contains(j.localDate)) {
            skippedJournals++;
            continue;
          }
          await db.into(db.journals).insert(JournalsCompanion.insert(
                localDate: j.localDate,
                content: j.content,
                mood: Value(j.mood),
                energy: Value(j.energy),
                tagsJson: Value(j.tagsJson),
                source: Value(j.source),
                aiGenerated: Value(j.aiGenerated),
                createdAt: j.createdAt,
                updatedAt: j.updatedAt,
                deletedAt: Value(j.deletedAt),
              ));
          existingJournalDates.add(j.localDate);
          addedJournals++;
        }
        // 健康：食物库 / 饮食 / 运动（按内容去重，不覆盖本地已有）
        final existingFoods = await db.select(db.foods).get();
        String foodKey(Food f) => '${f.name}|${f.brand ?? ''}|${f.kcalPer100g ?? ''}|${f.proteinPer100g ?? ''}|${f.carbsPer100g ?? ''}|${f.fatPer100g ?? ''}|${f.servingLabel ?? ''}|${f.servingGrams ?? ''}|${f.deletedAt != null ? 1 : 0}';
        final foodByKey = {for (final f in existingFoods) foodKey(f): f.id};
        final foodMap = <int, int>{};
        for (final f in tFoods) {
          final k = foodKey(f);
          final hit = foodByKey[k];
          if (hit != null) {
            foodMap[f.id] = hit;
            skippedFoods++;
            continue;
          }
          final id = await db.into(db.foods).insert(FoodsCompanion.insert(
                name: f.name,
                brand: Value(f.brand),
                kcalPer100g: Value(f.kcalPer100g),
                proteinPer100g: Value(f.proteinPer100g),
                carbsPer100g: Value(f.carbsPer100g),
                fatPer100g: Value(f.fatPer100g),
                servingLabel: Value(f.servingLabel),
                servingGrams: Value(f.servingGrams),
                deletedAt: Value(f.deletedAt),
                createdAt: f.createdAt,
                updatedAt: f.updatedAt,
              ));
          foodByKey[k] = id;
          foodMap[f.id] = id;
          addedFoods++;
        }
        final existingDiet = await db.select(db.dietLogs).get();
        String dietKey(DietLog d) => '${d.localDate}|${d.mealType}|${d.foodName}|${d.amountGrams ?? ''}|${d.kcal ?? ''}|${d.proteinG ?? ''}|${d.carbsG ?? ''}|${d.fatG ?? ''}|${d.note ?? ''}|${d.deletedAt != null ? 1 : 0}';
        final dietKeys = {for (final d in existingDiet) dietKey(d)};
        for (final d in tDiet) {
          final k = dietKey(d);
          if (dietKeys.contains(k)) {
            skippedDiet++;
            continue;
          }
          await db.into(db.dietLogs).insert(DietLogsCompanion.insert(
                localDate: d.localDate,
                mealType: d.mealType,
                foodId: Value(d.foodId == null ? null : foodMap[d.foodId]),
                foodName: d.foodName,
                amountGrams: Value(d.amountGrams),
                kcal: Value(d.kcal),
                proteinG: Value(d.proteinG),
                carbsG: Value(d.carbsG),
                fatG: Value(d.fatG),
                note: Value(d.note),
                tagsJson: Value(d.tagsJson),
                source: Value(d.source),
                aiGenerated: Value(d.aiGenerated),
                deletedAt: Value(d.deletedAt),
                createdAt: d.createdAt,
                updatedAt: d.updatedAt,
              ));
          dietKeys.add(k);
          addedDiet++;
        }
        final existingExercise = await db.select(db.exerciseLogs).get();
        String exKey(ExerciseLog e) => '${e.localDate}|${e.activityName}|${e.durationMin}|${e.met ?? ''}|${e.caloriesBurned ?? ''}|${e.distanceKm ?? ''}|${e.note ?? ''}|${e.deletedAt != null ? 1 : 0}';
        final exKeys = {for (final e in existingExercise) exKey(e)};
        for (final e in tExercise) {
          final k = exKey(e);
          if (exKeys.contains(k)) {
            skippedExercise++;
            continue;
          }
          await db.into(db.exerciseLogs).insert(ExerciseLogsCompanion.insert(
                localDate: e.localDate,
                activityName: e.activityName,
                category: Value(e.category),
                durationMin: e.durationMin,
                met: Value(e.met),
                caloriesBurned: Value(e.caloriesBurned),
                distanceKm: Value(e.distanceKm),
                note: Value(e.note),
                tagsJson: Value(e.tagsJson),
                source: Value(e.source),
                aiGenerated: Value(e.aiGenerated),
                deletedAt: Value(e.deletedAt),
                createdAt: e.createdAt,
                updatedAt: e.updatedAt,
              ));
          exKeys.add(k);
          addedExercise++;
        }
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
