import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/database.dart';

/// 标签服务（RFC-014）：tags 字典与实体 tags_json 双写，重命名/删除同事务同步所有实体。
class TagService {
  final AppDatabase db;
  const TagService(this.db);

  static List<String> decode(String json) {
    try {
      final list = jsonDecode(json);
      if (list is List) {
        return [for (final x in list) x.toString()].where((s) => s.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }

  static String encode(List<String> tags) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in tags) {
      final t = raw.trim();
      if (t.isNotEmpty && seen.add(t)) out.add(t);
    }
    return jsonEncode(out);
  }

  /// 同事务：对每个标签名 INSERT OR IGNORE 到 tags 字典。
  Future<void> sync(List<String> names) async {
    for (final n in names.map((e) => e.trim()).where((e) => e.isNotEmpty)) {
      await db.into(db.tags).insert(TagsCompanion.insert(name: n),
          mode: InsertMode.insertOrIgnore);
    }
  }

  Future<List<String>> allNames() async {
    final rows = await (db.select(db.tags)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    return [for (final r in rows) r.name];
  }

  /// 重命名：同事务批量替换所有实体 tags_json 中的旧名，并更新字典行。
  Future<void> rename(String oldName, String newName) async {
    final target = newName.trim();
    if (target.isEmpty) throw ArgumentError('标签名不能为空');
    await db.transaction(() async {
      await _replaceInAll(oldName, (tags) {
        final out = [for (final t in tags) if (t == oldName) target else t];
        // 合并去重
        return out.toSet().toList();
      });
      final oldRow = await (db.select(db.tags)..where((t) => t.name.equals(oldName))).getSingleOrNull();
      if (oldRow != null) {
        final exists = await (db.select(db.tags)..where((t) => t.name.equals(target))).getSingleOrNull();
        if (exists != null) {
          await (db.delete(db.tags)..where((t) => t.id.equals(oldRow.id))).go();
        } else {
          await (db.update(db.tags)..where((t) => t.id.equals(oldRow.id))).write(TagsCompanion(name: Value(target)));
        }
      } else {
        await db.into(db.tags).insert(TagsCompanion.insert(name: target), mode: InsertMode.insertOrIgnore);
      }
    });
  }

  /// 删除：同事务从所有实体 tags_json 移除该名称后再删字典行。
  Future<void> remove(String name) async {
    await db.transaction(() async {
      await _replaceInAll(name, (tags) => [for (final t in tags) if (t != name) t]);
      await (db.delete(db.tags)..where((t) => t.name.equals(name))).go();
    });
  }

  Future<void> _replaceInAll(String name, List<String> Function(List<String>) fn) async {
    final txnRows = await db.select(db.transactions).get();
    for (final r in txnRows) {
      final tags = decode(r.tagsJson);
      if (!tags.contains(name)) continue;
      await (db.update(db.transactions)..where((t) => t.id.equals(r.id)))
          .write(TransactionsCompanion(tagsJson: Value(encode(fn(tags)))));
    }
    final todoRows = await db.select(db.todos).get();
    for (final r in todoRows) {
      final tags = decode(r.tagsJson);
      if (!tags.contains(name)) continue;
      await (db.update(db.todos)..where((t) => t.id.equals(r.id)))
          .write(TodosCompanion(tagsJson: Value(encode(fn(tags)))));
    }
    final journalRows = await db.select(db.journals).get();
    for (final r in journalRows) {
      final tags = decode(r.tagsJson);
      if (!tags.contains(name)) continue;
      await (db.update(db.journals)..where((t) => t.id.equals(r.id)))
          .write(JournalsCompanion(tagsJson: Value(encode(fn(tags)))));
    }
  }
}
