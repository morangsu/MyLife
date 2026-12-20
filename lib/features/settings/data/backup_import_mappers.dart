part of 'backup_service.dart';

/// 导入阶段的业务表行映射 helper（从 importBackupImpl 拆出）。
Future<int> insertImportedJournal(AppDatabase db, Map<String, dynamic> j) {
  return db.into(db.journals).insert(JournalsCompanion.insert(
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
}

Future<void> insertImportedHealth(
  AppDatabase db,
  List<Map<String, dynamic>> Function(String) rows,
  Map<int, int> foodMap,
  Map<int, int> dietMap,
  Map<int, int> exerciseMap,
) async {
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
}

Future<void> insertImportedTodoSubtask(AppDatabase db, Map<String, dynamic> j, int todoId) async {
  await db.into(db.todoSubtasks).insert(TodoSubtasksCompanion.insert(
        todoId: todoId,
        title: j['title'] as String,
        done: Value(j['done'] as bool? ?? false),
        sortOrder: Value(j['sortOrder'] as int? ?? 0),
        createdAt: j['createdAt'] as int,
        updatedAt: j['updatedAt'] as int,
        deletedAt: Value(j['deletedAt'] as int?),
      ));
}
