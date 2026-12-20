part of 'health_repository.dart';

/// 健康仓库：自定义食物与运动日志写入（从主文件拆出）。
extension HealthRepositoryWrites on HealthRepository {
  Future<int> saveCustomFoodImpl({
    int? id,
    required String name,
    String? brand,
    double? kcalPer100g,
    double? proteinPer100g,
    double? carbsPer100g,
    double? fatPer100g,
    String? servingLabel,
    double? servingGrams,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError(AppStrings.trData('食物名称不能为空'));
    _nonNegative(kcalPer100g, '热量');
    _nonNegative(proteinPer100g, '蛋白质');
    _nonNegative(carbsPer100g, '碳水');
    _nonNegative(fatPer100g, '脂肪');
    _positive(servingGrams, '参考份量');
    final nowMs = clock.now().millisecondsSinceEpoch;
    final b = _nonEmpty(brand);
    final sl = _nonEmpty(servingLabel);
    if (id == null) {
      return db.into(db.foods).insert(FoodsCompanion.insert(
            name: n,
            brand: Value(b),
            kcalPer100g: Value(kcalPer100g),
            proteinPer100g: Value(proteinPer100g),
            carbsPer100g: Value(carbsPer100g),
            fatPer100g: Value(fatPer100g),
            servingLabel: Value(sl),
            servingGrams: Value(servingGrams),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
    }
    final existing = await (db.select(db.foods)..where((f) => f.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError(AppStrings.trData('食物不存在'));
    await (db.update(db.foods)..where((f) => f.id.equals(id))).write(FoodsCompanion(
      name: Value(n),
      brand: Value(b),
      kcalPer100g: Value(kcalPer100g),
      proteinPer100g: Value(proteinPer100g),
      carbsPer100g: Value(carbsPer100g),
      fatPer100g: Value(fatPer100g),
      servingLabel: Value(sl),
      servingGrams: Value(servingGrams),
      updatedAt: Value(nowMs),
    ));
    return id;
  }

  Future<int> createExerciseLogImpl({
    required String localDate,
    required String activityName,
    String? category,
    required int durationMin,
    double? met,
    double? caloriesBurned,
    double? distanceKm,
    String? note,
    List<String> tags = const [],
    String source = 'manual',
    bool aiGenerated = false,
  }) async {
    final date = _checkDate(localDate);
    final name = activityName.trim();
    if (name.isEmpty) throw ArgumentError(AppStrings.trData('运动名称不能为空'));
    if (durationMin <= 0) throw ArgumentError(AppStrings.trData('运动时长需大于 0 分钟'));
    _nonNegative(met, 'MET');
    _nonNegative(caloriesBurned, '消耗热量');
    _nonNegative(distanceKm, '距离');
    final src = _checkSource(source);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final id = await db.transaction(() async {
      final id = await db.into(db.exerciseLogs).insert(ExerciseLogsCompanion.insert(
            localDate: date,
            activityName: name,
            category: Value(_nonEmpty(category)),
            durationMin: durationMin,
            met: Value(met),
            caloriesBurned: Value(caloriesBurned),
            distanceKm: Value(distanceKm),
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
    scheduleMicrotask(() => onEmbeddingNeeded?.call('exercise', id));
    return id;
  }

  Future<void> updateExerciseLogImpl(
    int id, {
    required String localDate,
    required String activityName,
    String? category,
    required int durationMin,
    double? met,
    double? caloriesBurned,
    double? distanceKm,
    String? note,
    List<String> tags = const [],
  }) async {
    final date = _checkDate(localDate);
    final name = activityName.trim();
    if (name.isEmpty) throw ArgumentError(AppStrings.trData('运动名称不能为空'));
    if (durationMin <= 0) throw ArgumentError(AppStrings.trData('运动时长需大于 0 分钟'));
    _nonNegative(met, 'MET');
    _nonNegative(caloriesBurned, '消耗热量');
    _nonNegative(distanceKm, '距离');
    final nowMs = clock.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      await (db.update(db.exerciseLogs)..where((e) => e.id.equals(id))).write(ExerciseLogsCompanion(
        localDate: Value(date),
        activityName: Value(name),
        category: Value(_nonEmpty(category)),
        durationMin: Value(durationMin),
        met: Value(met),
        caloriesBurned: Value(caloriesBurned),
        distanceKm: Value(distanceKm),
        note: Value(_nonEmpty(note)),
        tagsJson: Value(TagService.encode(tags)),
        updatedAt: Value(nowMs),
      ));
      if (tags.isNotEmpty) await this.tags.sync(tags);
    });
    scheduleMicrotask(() => onEmbeddingNeeded?.call('exercise', id));
  }
}
