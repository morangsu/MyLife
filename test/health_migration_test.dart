import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/database/database.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

void main() {
  test('schema v2 → v3 迁移：创建健康表、重建 CHECK 约束并保留既有向量/审计数据', () async {
    final dir = await Directory.systemTemp.createTemp('mylife_schema_migration_');
    final file = File('${dir.path}${Platform.pathSeparator}v2.db');
    try {
      final raw = sql.sqlite3.open(file.path);
      raw.execute('''
        CREATE TABLE embeddings (
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          entity_type TEXT NOT NULL CHECK (entity_type IN ('transaction', 'todo', 'journal')),
          entity_id INTEGER NOT NULL,
          chunk_hash TEXT NOT NULL,
          chunk_text TEXT NOT NULL,
          embedding BLOB NOT NULL,
          model_version TEXT NOT NULL,
          updated_at INTEGER NOT NULL,
          UNIQUE (entity_type, entity_id, chunk_hash)
        );
      ''');
      raw.execute('''
        CREATE TABLE ai_audit_logs (
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          actor TEXT NOT NULL CHECK (actor IN ('ai', 'ocr', 'user')),
          action TEXT NOT NULL CHECK (action IN ('create', 'update')),
          entity_type TEXT NOT NULL CHECK (entity_type IN ('transaction', 'journal', 'todo', 'budget', 'credit_card', 'credit_card_bill')),
          entity_id INTEGER NOT NULL,
          before_json TEXT,
          after_json TEXT,
          created_at INTEGER NOT NULL
        );
      ''');
      raw.execute("INSERT INTO embeddings (entity_type, entity_id, chunk_hash, chunk_text, embedding, model_version, updated_at) VALUES ('transaction', 7, 'h1', '旧文本', X'01020304', 'm', 1)");
      raw.execute("INSERT INTO ai_audit_logs (actor, action, entity_type, entity_id, before_json, after_json, created_at) VALUES ('ai', 'create', 'transaction', 7, NULL, '{}', 1)");
      raw.execute('PRAGMA user_version = 2');
      raw.dispose();

      final db = AppDatabase.file(file);
      final foods = await db.select(db.foods).get();
      final diets = await db.select(db.dietLogs).get();
      final exercises = await db.select(db.exerciseLogs).get();
      expect(foods, isEmpty);
      expect(diets, isEmpty);
      expect(exercises, isEmpty);
      final embs = await db.select(db.embeddings).get();
      expect(embs.single.entityType, 'transaction');
      expect(embs.single.chunkHash, 'h1');
      expect(embs.single.chunkText, '旧文本');
      final audits = await db.select(db.aiAuditLogs).get();
      expect(audits.single.entityType, 'transaction');
      expect(audits.single.entityId, 7);

      // 重建后的 CHECK 约束允许 health 实体类型
      await db.into(db.embeddings).insert(EmbeddingsCompanion.insert(
        entityType: 'diet', entityId: 1, chunkHash: 'h2', chunkText: '饮食',
        embedding: Uint8List.fromList([1, 2, 3, 4]), modelVersion: 'm', updatedAt: 2,
      ));
      await db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
        actor: 'ai', action: 'create', entityType: 'exercise', entityId: 2, createdAt: 2,
      ));
      expect((await db.select(db.embeddings).get()).length, 2);
      expect((await db.select(db.aiAuditLogs).get()).length, 2);
      expect(await db.select(db.syncItems).get(), isEmpty, reason: 'v4 迁移创建增量同步元数据表');
      expect(await db.select(db.attachments).get(), isEmpty, reason: 'v5 迁移创建附件表');
      await db.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });
}