part of 'backup_service.dart';

/// 合并恢复：分类与标签阶段（从 mergeBackupImpl 拆出）。
Future<void> mergeCategories(AppDatabase db, List<Category> tCats, Map<int, int> catMap) async {
  final existingCats = await db.select(db.categories).get();
  final catByName = {for (final c in existingCats) c.name: c.id};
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
}

Future<void> mergeTags(AppDatabase db, List<Tag> tTags) async {
  for (final tag in tTags) {
    await db.into(db.tags).insert(TagsCompanion.insert(name: tag.name), mode: InsertMode.insertOrIgnore);
  }
}
