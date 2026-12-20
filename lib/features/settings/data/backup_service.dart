import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../attachments/data/attachment_service.dart';
import 'backup_codec.dart';

/// 本地备份（§10.1 / RFC-030）：
/// - zip 包：data.json（schema_version=1 + 全部表数据）+ images/
/// - 恢复：严格两阶段（关联列置 NULL 插入 → 建 ID 映射 → 第二遍 UPDATE 回填），同一事务
class BackupService {
  final AppDatabase db;
  final Clock clock;
  final AttachmentService attachments;

  BackupService(this.db, this.clock, {AttachmentService? attachments})
      : attachments = attachments ?? AttachmentService(db: db, clock: clock);

  static const int schemaVersion = 3;

  Future<Directory> backupDir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(base.path, 'backups'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<List<File>> listBackups() async {
    final d = await backupDir();
    final files = d.listSync().whereType<File>().where((f) => f.path.endsWith('.zip') || f.path.endsWith('.backup')).toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<Map<String, dynamic>> _dump() async {
    final txns = await db.select(db.transactions).get();
    final cats = await db.select(db.categories).get();
    final repays = await db.select(db.repayableItems).get();
    final usages = await db.select(db.usageLogs).get();
    final subs = await db.select(db.subscriptions).get();
    final ins = await db.select(db.insurances).get();
    final invs = await db.select(db.invoices).get();
    final cards = await db.select(db.creditCards).get();
    final bills = await db.select(db.creditCardBills).get();
    final budgets = await db.select(db.budgets).get();
    final alerts = await db.select(db.budgetAlerts).get();
    final todos = await db.select(db.todos).get();
    final journals = await db.select(db.journals).get();
    final tags = await db.select(db.tags).get();
    final embs = await db.select(db.embeddings).get();
    final audits = await db.select(db.aiAuditLogs).get();
    final syncs = await db.select(db.syncStates).get();
    final subtasks = await db.select(db.todoSubtasks).get();
    final foods = await db.select(db.foods).get();
    final dietLogs = await db.select(db.dietLogs).get();
    final exerciseLogs = await db.select(db.exerciseLogs).get();
    final atts = await db.select(db.attachments).get();
    final attFiles = <String, String>{};
    for (final a in atts) {
      if (attFiles.containsKey(a.localPath)) continue;
      final plain = await attachments.readPlainOrNull(a.localPath);
      if (plain != null) attFiles[a.localPath] = base64Encode(plain);
    }
    return {
      'schema_version': schemaVersion,
      'exported_at': clock.now().millisecondsSinceEpoch,
      'tables': {
        'transactions': [for (final r in txns) r.toJson()],
        'categories': [for (final r in cats) r.toJson()],
        'repayable_items': [for (final r in repays) r.toJson()],
        'usage_logs': [for (final r in usages) r.toJson()],
        'subscriptions': [for (final r in subs) r.toJson()],
        'insurances': [for (final r in ins) r.toJson()],
        'invoices': [for (final r in invs) r.toJson()],
        'credit_cards': [for (final r in cards) r.toJson()],
        'credit_card_bills': [for (final r in bills) r.toJson()],
        'budgets': [for (final r in budgets) r.toJson()],
        'budget_alerts': [for (final r in alerts) r.toJson()],
        'todos': [for (final r in todos) r.toJson()],
        'journals': [for (final r in journals) r.toJson()],
        'tags': [for (final r in tags) r.toJson()],
        'embeddings': [for (final r in embs) r.toJson()],
        'ai_audit_logs': [for (final r in audits) r.toJson()],
        'sync_state': [for (final r in syncs) r.toJson()],
        'todo_subtasks': [for (final r in subtasks) r.toJson()],
        'foods': [for (final r in foods) r.toJson()],
        'diet_logs': [for (final r in dietLogs) r.toJson()],
        'exercise_logs': [for (final r in exerciseLogs) r.toJson()],
        'attachments': [for (final r in atts) r.toJson()],
      },
      'attachment_files': attFiles,
    };
  }

  /// 导出备份：默认明文 zip；传 password 时用 AES-256-GCM 加密为 .backup（RFC-018）。
  Future<File> exportBackup({String? password}) async {
    if (password != null && password.isNotEmpty && password.length < 12) {
      throw const FormatException('备份密码至少 12 位');
    }
    final data = await _dump();
    final encrypted = password != null && password.isNotEmpty;
    // 图片目录占位由 backup_codec 统一维护（images/README.txt）；重计算放后台 isolate
    final bytes = await encodeBackupInIsolate(data, password: encrypted ? password : null);
    final now = clock.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final ext = encrypted ? 'backup' : 'zip';
    final name = 'mylife_backup_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}.$ext';
    final dir = await backupDir();
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes);
    return file;
  }

  /// 云同步上传（v3）：用 256-bit 高熵同步密钥（HKDF-SHA256 + AES-256-GCM）生成容器字节。
  Future<Uint8List> exportEncryptedBytesWithKey(Uint8List key) async {
    final data = await _dump();
    return encodeBackupInIsolate(data, key: key);
  }

  /// 仅用于云同步上传（旧口令兼容）：在内存中生成加密备份容器字节（AES-256-GCM，绝不明文出网）。
  Future<Uint8List> exportEncryptedBytes(String password) async {
    if (password.length < 12) throw const FormatException('同步加密口令至少 12 位');
    final data = await _dump();
    return encodeBackupInIsolate(data, password: password);
  }

  /// 从备份文件恢复（整库替换），返回恢复报告。加密 .backup 需提供 password 或同步 key。
  Future<String> importBackup(File file, {String? password, Uint8List? key}) async {
    final bytes = await file.readAsBytes();
    // 解密 + 解压 + JSON 解析全部在后台 isolate；主 isolate 只做 DB 恢复
    final decoded = await decodeBackupInIsolate(bytes, password: password, key: key);
    final version = decoded['schema_version'];
    if (version == null) {
      // 缺失按 v1（最早基线）尝试
    } else if (version is! int) {
      throw const FormatException('schema_version 非法');
    } else if (version > schemaVersion) {
      throw FormatException('备份版本 $version 高于当前支持版本 $schemaVersion，请升级 App');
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
              kcalPer100g: Value(_optDouble(j['kcalPer100g'])),
              proteinPer100g: Value(_optDouble(j['proteinPer100g'])),
              carbsPer100g: Value(_optDouble(j['carbsPer100g'])),
              fatPer100g: Value(_optDouble(j['fatPer100g'])),
              servingLabel: Value(j['servingLabel'] as String?),
              servingGrams: Value(_optDouble(j['servingGrams'])),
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
              amountGrams: Value(_optDouble(j['amountGrams'])),
              kcal: Value(_optDouble(j['kcal'])),
              proteinG: Value(_optDouble(j['proteinG'])),
              carbsG: Value(_optDouble(j['carbsG'])),
              fatG: Value(_optDouble(j['fatG'])),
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
              met: Value(_optDouble(j['met'])),
              caloriesBurned: Value(_optDouble(j['caloriesBurned'])),
              distanceKm: Value(_optDouble(j['distanceKm'])),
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

  /// 合并恢复（优化 10）：在当前数据之上并入备份内容（不删除现有记录）。
  /// 复用整库恢复逻辑在临时内存库解析备份（含解密/校验/ID 重映射），再按自然键去重后并入主库；
  /// 向量/AI 审计/同步状态/预算提醒去抖标记不合并（可重建索引/重算）。
  Future<String> mergeBackup(File file, {String? password, Uint8List? key}) async {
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

  static String _txnKey(int occurredAt, String kind, int amountCents, String localDate, String? note, bool deleted) =>
      '$occurredAt|$kind|$amountCents|$localDate|${note ?? ''}|${deleted ? 1 : 0}';

  static String _safeName(String name) {
    final base = name.split(RegExp(r'[\\/]')).last.trim();
    return base.isEmpty ? 'attachment' : base;
  }

  static double? _optDouble(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }
}
