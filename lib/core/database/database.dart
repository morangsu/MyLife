import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'sqlite_vector_loader.dart';
import 'tables.dart';

part 'database.g.dart';

/// 本地加密密钥在系统安全存储中的 key 名（AI 不可触达）。
const String dbEncryptionKeyStorageName = 'mylife.db.key';

/// SQLCipher PRAGMA 语句（字符串内单引号转义为两个单引号，防注入）。
String sqlCipherKeyPragma(String key) => "PRAGMA key = '${key.replaceAll("'", "''")}'";

@DriftDatabase(tables: [
  Transactions,
  Categories,
  RepayableItems,
  UsageLogs,
  Subscriptions,
  Insurances,
  Invoices,
  CreditCards,
  CreditCardBills,
  Budgets,
  BudgetAlerts,
  Todos,
  Journals,
  Tags,
  Embeddings,
  AiAuditLogs,
  SyncStates,
  AppSettings,
  TodoSubtasks,
  Foods,
  DietLogs,
  ExerciseLogs,
  Attachments,
  SyncItems,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// 生产：SQLCipher 变体的 SQLite 文件数据库（drift_flutter 负责后台 isolate）。
  /// 未加密：后台 DB isolate 打开前注册 sqlite-vector 扩展（auto-extension）。
  /// 加密：不注册扩展（auto extension 早于 PRAGMA key 会失败），检索层自动降级 Dart 余弦。
  factory AppDatabase.open({String? cipherKey, String? databasePath}) {
    final encrypted = cipherKey != null && cipherKey.isNotEmpty;
    if (!encrypted) ensureSqliteVectorLoaded();
    return AppDatabase._open(cipherKey, encrypted: encrypted, databasePath: databasePath);
  }

  AppDatabase._open(String? cipherKey, {required bool encrypted, String? databasePath})
      : super(driftDatabase(
          name: 'my_life',
          native: DriftNativeOptions(
            databasePath: databasePath == null ? null : () async => databasePath,
            // 主 isolate 与 WorkManager 后台回调共享同一 DB isolate，避免冷启动并发打开导致的 database is locked
            shareAcrossIsolates: true,
            isolateSetup: encrypted
                ? null
                : () {
                    ensureSqliteVectorLoaded();
                  },
            setup: encrypted ? (db) => db.execute(sqlCipherKeyPragma(cipherKey!)) : null,
          ),
        ));

  /// 测试/指定文件：内存或本地文件打开（可带 SQLCipher key）。
  /// 注意：不自动注册 sqlite-vector（auto-extension 为进程全局，会影响同进程后续加密库打开）；
  /// 需要向量扩展的调用方先显式调用 ensureSqliteVectorLoaded()。
  AppDatabase.memory({String? cipherKey})
      : super(NativeDatabase.memory(
          setup: (cipherKey == null || cipherKey.isEmpty)
              ? null
              : (db) => db.execute(sqlCipherKeyPragma(cipherKey)),
        ));

  AppDatabase.file(File file, {String? cipherKey})
      : super(NativeDatabase(
          file,
          setup: (cipherKey == null || cipherKey.isEmpty)
              ? null
              : (db) => db.execute(sqlCipherKeyPragma(cipherKey)),
        ));

  @override
  int get schemaVersion => 5;

  /// 当前 SQLite 库是否为 SQLCipher（返回 cipher_version；普通 SQLite 返回 null）。
  Future<String?> cipherVersion() async {
    try {
      final rows = await customSelect('PRAGMA cipher_version').get();
      if (rows.isEmpty) return null;
      final values = rows.first.data.values;
      if (values.isEmpty) return null;
      return values.first?.toString();
    } catch (_) {
      return null;
    }
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(appSettings);
            await m.createTable(todoSubtasks);
            await m.addColumn(invoices, invoices.imageSha256);
            await m.addColumn(todos, todos.repeatRule);
            await m.addColumn(journals, journals.mood);
            await m.addColumn(journals, journals.energy);
          }
          if (from < 3) {
            await m.createTable(foods);
            await m.createTable(dietLogs);
            await m.createTable(exerciseLogs);
            // 重建 embeddings / ai_audit_logs 以更新 entity_type CHECK 并保留既有数据
            await customStatement('ALTER TABLE embeddings RENAME TO embeddings_v2_old');
            await m.createTable(embeddings);
            await customStatement(
              'INSERT INTO embeddings (id, entity_type, entity_id, chunk_hash, chunk_text, embedding, model_version, updated_at) '
              'SELECT id, entity_type, entity_id, chunk_hash, chunk_text, embedding, model_version, updated_at FROM embeddings_v2_old',
            );
            await customStatement('DROP TABLE embeddings_v2_old');
            await customStatement('ALTER TABLE ai_audit_logs RENAME TO ai_audit_logs_v2_old');
            await m.createTable(aiAuditLogs);
            await customStatement(
              'INSERT INTO ai_audit_logs (id, actor, action, entity_type, entity_id, before_json, after_json, created_at) '
              'SELECT id, actor, action, entity_type, entity_id, before_json, after_json, created_at FROM ai_audit_logs_v2_old',
            );
            await customStatement('DROP TABLE ai_audit_logs_v2_old');
          }
          if (from < 4) {
            await m.createTable(syncItems);
          }
          if (from < 5) {
            await m.createTable(attachments);
            final now = DateTime.now().millisecondsSinceEpoch;
            final hasInvoices = await customSelect("SELECT name FROM sqlite_master WHERE type='table' AND name='invoices'").get();
            if (hasInvoices.isNotEmpty) {
            await customStatement(
              "INSERT INTO attachments (owner_type, owner_id, sha256, file_name, mime, size_bytes, local_path, deleted_at, created_at, updated_at) "
              "SELECT 'invoice', transaction_id, COALESCE(image_sha256, ''), 'invoice_' || transaction_id || CASE WHEN lower(image_path) LIKE '%.pdf' THEN '.pdf' WHEN lower(image_path) LIKE '%.png' THEN '.png' ELSE '.jpg' END, "
              "CASE WHEN lower(image_path) LIKE '%.pdf' THEN 'application/pdf' WHEN lower(image_path) LIKE '%.png' THEN 'image/png' ELSE 'image/jpeg' END, 0, image_path, NULL, ?, ? "
              "FROM invoices WHERE image_path IS NOT NULL AND image_path != ''",
              [now, now],
            );
            }
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
