part of 'health_repository.dart';

/// 健康仓库：目标读写与食物库查询/删除（从主文件拆出）。
extension HealthRepositoryFoods on HealthRepository {
  Future<HealthTargets> loadTargetsImpl() async {
    double? parseD(String? s) => s == null ? null : double.tryParse(s);
    final weightRaw = parseD(await settings.get(HealthRepository.weightKey));
    final weight = (weightRaw ?? 60).clamp(20.0, 400.0).toDouble();
    final target = (await settings.getInt(HealthRepository.targetKcalKey) ?? 2000).clamp(800, 10000);
    final heightRaw = parseD(await settings.get(HealthRepository.heightKey));
    final height = (heightRaw != null && heightRaw >= 100 && heightRaw <= 250) ? heightRaw : null;
    return HealthTargets(
      weightKg: weight,
      targetKcal: target,
      heightCm: height,
      targetProteinG: parseD(await settings.get(HealthRepository.targetProteinKey)),
      targetCarbsG: parseD(await settings.get(HealthRepository.targetCarbsKey)),
      targetFatG: parseD(await settings.get(HealthRepository.targetFatKey)),
    );
  }

  Future<void> saveTargetsImpl(HealthTargets t) async {
    if (t.weightKg < 20 || t.weightKg > 400) throw ArgumentError(AppStrings.trData('体重需在 20–400 kg 之间'));
    if (t.targetKcal < 800 || t.targetKcal > 10000) throw ArgumentError(AppStrings.trData('每日热量目标需在 800–10000 千卡之间'));
    if (t.heightCm != null && (t.heightCm! < 100 || t.heightCm! > 250)) throw ArgumentError(AppStrings.trData('身高需在 100–250 cm 之间'));
    _nonNegative(t.targetProteinG, '蛋白质目标');
    _nonNegative(t.targetCarbsG, '碳水目标');
    _nonNegative(t.targetFatG, '脂肪目标');
    await settings.set(HealthRepository.weightKey, t.weightKg.toString());
    await settings.set(HealthRepository.targetKcalKey, '${t.targetKcal}');
    Future<void> putNullable(String key, double? v) async {
      if (v == null) {
        await settings.delete(key);
      } else {
        await settings.set(key, v.toString());
      }
    }
    await putNullable(HealthRepository.heightKey, t.heightCm);
    await putNullable(HealthRepository.targetProteinKey, t.targetProteinG);
    await putNullable(HealthRepository.targetCarbsKey, t.targetCarbsG);
    await putNullable(HealthRepository.targetFatKey, t.targetFatG);
  }

  // ---------- 食物库 ----------

  FoodOption _foodFromRow(Food r) => FoodOption(
        id: r.id,
        name: r.name,
        brand: r.brand,
        category: '自定义',
        kcalPer100g: r.kcalPer100g,
        proteinPer100g: r.proteinPer100g,
        carbsPer100g: r.carbsPer100g,
        fatPer100g: r.fatPer100g,
        servingLabel: r.servingLabel,
        servingGrams: r.servingGrams,
      );

  /// 内置 + 自定义（未删除）；[query] 按名称/品牌/分类模糊匹配。

  Future<List<FoodOption>> listFoodsImpl({String query = ''}) async {
    final customRows = await (db.select(db.foods)..where((f) => f.deletedAt.isNull())).get();
    final all = <FoodOption>[...builtinFoods, ...customRows.map(_foodFromRow)];
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where((f) => f.name.toLowerCase().contains(q) || (f.brand ?? '').toLowerCase().contains(q) || f.category.toLowerCase().contains(q))
        .toList();
  }

  /// 按名称查找（内置优先，再查自定义启用项），用于 AI 工具估算营养。
  Future<FoodOption?> findFoodByNameImpl(String name) async {
    final builtin = findBuiltinFoodByName(name);
    if (builtin != null) return builtin;
    final n = name.trim();
    if (n.isEmpty) return null;
    final row = await (db.select(db.foods)..where((f) => f.deletedAt.isNull() & f.name.equals(n))).getSingleOrNull();
    return row == null ? null : _foodFromRow(row);
  }

  Future<void> deleteCustomFoodImpl(int id) async {
    final nowMs = clock.now().millisecondsSinceEpoch;
    await (db.update(db.foods)..where((f) => f.id.equals(id) & f.deletedAt.isNull())).write(FoodsCompanion(
      deletedAt: Value(nowMs),
      updatedAt: Value(nowMs),
    ));
  }

  // ---------- 饮食记录 ----------
}
