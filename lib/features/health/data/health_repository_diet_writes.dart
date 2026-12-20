part of 'health_repository.dart';

/// 健康仓库：饮食日志创建与更新（从主文件拆出）。
extension HealthRepositoryDietWrites on HealthRepository {
  Future<int> createDietLogImpl({
    required String localDate,
    required String mealType,
    int? foodId,
    required String foodName,
    double? amountGrams,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    String? note,
    List<String> tags = const [],
    String source = 'manual',
    bool aiGenerated = false,
  }) async {
    final date = _checkDate(localDate);
    final meal = _checkMeal(mealType);
    final name = foodName.trim();
    if (name.isEmpty) throw ArgumentError(AppStrings.trData('食物名称不能为空'));
    _nonNegative(amountGrams, '份量');
    _nonNegative(kcal, '热量');
    _nonNegative(proteinG, '蛋白质');
    _nonNegative(carbsG, '碳水');
    _nonNegative(fatG, '脂肪');
    final src = _checkSource(source);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final id = await db.transaction(() async {
      final id = await db.into(db.dietLogs).insert(DietLogsCompanion.insert(
            localDate: date,
            mealType: meal,
            foodId: Value(foodId),
            foodName: name,
            amountGrams: Value(amountGrams),
            kcal: Value(kcal),
            proteinG: Value(proteinG),
            carbsG: Value(carbsG),
            fatG: Value(fatG),
            note: Value(_nonEmpty(note)),
            tagsJson: Value(TagService.encode(tags)),
            source: Value(src),
            aiGenerated: Value(aiGenerated),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
      return id;
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('diet', id));
    return id;
  }

  Future<void> updateDietLogImpl(
    int id, {
    required String localDate,
    required String mealType,
    int? foodId,
    required String foodName,
    double? amountGrams,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    String? note,
    List<String> tags = const [],
  }) async {
    final date = _checkDate(localDate);
    final meal = _checkMeal(mealType);
    final name = foodName.trim();
    if (name.isEmpty) throw ArgumentError(AppStrings.trData('食物名称不能为空'));
    _nonNegative(amountGrams, '份量');
    _nonNegative(kcal, '热量');
    _nonNegative(proteinG, '蛋白质');
    _nonNegative(carbsG, '碳水');
    _nonNegative(fatG, '脂肪');
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      await (db.update(db.dietLogs)..where((d) => d.id.equals(id))).write(DietLogsCompanion(
        localDate: Value(date),
        mealType: Value(meal),
        foodId: Value(foodId),
        foodName: Value(name),
        amountGrams: Value(amountGrams),
        kcal: Value(kcal),
        proteinG: Value(proteinG),
        carbsG: Value(carbsG),
        fatG: Value(fatG),
        note: Value(_nonEmpty(note)),
        tagsJson: Value(TagService.encode(tags)),
        updatedAt: Value(nowMs),
      ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('diet', id));
  }
}
