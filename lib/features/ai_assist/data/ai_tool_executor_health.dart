part of 'ai_tool_executor.dart';

/// AI 工具执行器：饮食/运动记录写入处理（从主文件拆出）。
extension AiToolExecutorHealth on AiToolExecutor {
  Future<AiToolResult> createDietEntryImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final date = _parseHealthDate(a['local_date'], clock);
    final meal = a['meal_type']?.toString().trim() ?? '';
    if (!mealTypes.contains(meal)) throw AiToolViolation(AppStrings.trData('meal_type 必须为 breakfast/lunch/dinner/snack'));
    final foodName = a['food_name']?.toString().trim() ?? '';
    if (foodName.isEmpty) throw AiToolViolation(AppStrings.trData('food_name 不能为空'));
    final amount = _optionalDouble(a, 'amount_grams');
    if (amount != null && amount <= 0) throw AiToolViolation(AppStrings.trData('amount_grams 必须大于 0'));
    var kcal = _optionalDouble(a, 'kcal');
    var protein = _optionalDouble(a, 'protein_g');
    var carbs = _optionalDouble(a, 'carbs_g');
    var fat = _optionalDouble(a, 'fat_g');
    _checkNonNegative(kcal, 'kcal');
    _checkNonNegative(protein, 'protein_g');
    _checkNonNegative(carbs, 'carbs_g');
    _checkNonNegative(fat, 'fat_g');
    int? foodId;
    FoodOption? food = findBuiltinFoodByName(foodName);
    if (food == null) {
      final row = await (db.select(db.foods)..where((f) => f.deletedAt.isNull() & f.name.equals(foodName))).getSingleOrNull();
      if (row != null) {
        foodId = row.id;
        food = FoodOption(
          id: row.id,
          name: row.name,
          brand: row.brand,
          category: '自定义',
          kcalPer100g: row.kcalPer100g,
          proteinPer100g: row.proteinPer100g,
          carbsPer100g: row.carbsPer100g,
          fatPer100g: row.fatPer100g,
          servingLabel: row.servingLabel,
          servingGrams: row.servingGrams,
        );
      }
    }
    if (amount != null && food != null) {
      kcal ??= food.kcalFor(amount);
      protein ??= food.proteinFor(amount);
      carbs ??= food.carbsFor(amount);
      fat ??= food.fatFor(amount);
    }
    final tagsList = _readTags(a['tags_json']);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final note = _optionalText(a['note']);
    return db.transaction(() async {
      final id = await db.into(db.dietLogs).insert(DietLogsCompanion.insert(
            localDate: date,
            mealType: meal,
            foodId: Value(foodId),
            foodName: foodName,
            amountGrams: Value(amount),
            kcal: Value(kcal),
            proteinG: Value(protein),
            carbsG: Value(carbs),
            fatG: Value(fat),
            note: Value(note),
            tagsJson: Value(TagService.encode(tagsList)),
            source: const Value('ai'),
            aiGenerated: const Value(true),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await tags.sync(tagsList);
      final after = {
        'local_date': date,
        'meal_type': meal,
        'food_name': foodName,
        'amount_grams': amount,
        'kcal': kcal,
        'protein_g': protein,
        'carbs_g': carbs,
        'fat_g': fat,
        'note': note,
        'tags_json': TagService.encode(tagsList),
        '_updated_at': nowMs,
      };
      final auditId = await _audit(action: 'create', entityType: 'diet', entityId: id, before: null, after: after);
      return AiToolResult(
        tool: spec.name,
        entityType: 'diet',
        entityId: id,
        action: 'create',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        after: after,
      );
    });
  }

  // ---------- createExerciseEntry ----------

  Future<AiToolResult> createExerciseEntryImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final date = _parseHealthDate(a['local_date'], clock);
    final name = a['activity_name']?.toString().trim() ?? '';
    if (name.isEmpty) throw AiToolViolation(AppStrings.trData('activity_name 不能为空'));
    final duration = _requireInt(a, 'duration_min');
    if (duration <= 0 || duration > 1440) throw AiToolViolation(AppStrings.trData('duration_min 需在 1–1440 分钟之间'));
    var met = _optionalDouble(a, 'met');
    _checkNonNegative(met, 'met');
    if (met != null && met <= 0) throw AiToolViolation(AppStrings.trData('met 必须大于 0'));
    if (met != null && met > 30) throw AiToolViolation(AppStrings.trData('met 过高'));
    var burned = _optionalDouble(a, 'calories_burned');
    _checkNonNegative(burned, 'calories_burned');
    final distance = _optionalDouble(a, 'distance_km');
    _checkNonNegative(distance, 'distance_km');
    final preset = exercisePresetByName(name);
    met ??= preset?.met ?? 4.0;
    if (burned == null) {
      double weight = 60;
      final row = await (db.select(db.appSettings)..where((s) => s.key.equals('health.weight_kg'))).getSingleOrNull();
      final parsed = row == null ? null : double.tryParse(row.value);
      if (parsed != null && parsed >= 20 && parsed <= 400) weight = parsed;
      burned = (estimateCaloriesBurned(met: met, weightKg: weight, minutes: duration) * 10).round() / 10;
    }
    final tagsList = _readTags(a['tags_json']);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final note = _optionalText(a['note']);
    return db.transaction(() async {
      final id = await db.into(db.exerciseLogs).insert(ExerciseLogsCompanion.insert(
            localDate: date,
            activityName: name,
            category: Value(preset?.category),
            durationMin: duration,
            met: Value(met),
            caloriesBurned: Value(burned),
            distanceKm: Value(distance),
            note: Value(note),
            tagsJson: Value(TagService.encode(tagsList)),
            source: const Value('ai'),
            aiGenerated: const Value(true),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await tags.sync(tagsList);
      final after = {
        'local_date': date,
        'activity_name': name,
        'duration_min': duration,
        'met': met,
        'calories_burned': burned,
        'distance_km': distance,
        'note': note,
        'tags_json': TagService.encode(tagsList),
        '_updated_at': nowMs,
      };
      final auditId = await _audit(action: 'create', entityType: 'exercise', entityId: id, before: null, after: after);
      return AiToolResult(
        tool: spec.name,
        entityType: 'exercise',
        entityId: id,
        action: 'create',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        after: after,
      );
    });
  }

  // ---------- helpers ----------
}
