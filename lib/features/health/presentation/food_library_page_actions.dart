part of 'food_library_page.dart';

/// 食物库页：加载、新增、编辑与删除自定义食物等状态动作（从页面拆出）。
extension _FoodLibraryPageActions on _FoodLibraryPageState {
  Future<void> loadImpl() async {
    final list = await _s!.health.listFoods();
    if (mounted) applyState(() { _foods = list; _loading = false; });
  }

  Future<void> addImpl() async {
    final data = await showDialog<_FoodFormData>(context: context, builder: (ctx) => const _FoodEditDialog());
    if (data == null || !mounted) return;
    try {
      await _s!.health.saveCustomFood(
        name: data.name,
        brand: data.brand,
        kcalPer100g: data.kcal,
        proteinPer100g: data.protein,
        carbsPer100g: data.carbs,
        fatPer100g: data.fat,
        servingLabel: data.servingLabel,
        servingGrams: data.servingGrams,
      );
      _s!.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> editImpl(FoodOption food) async {
    final data = await showDialog<_FoodFormData>(context: context, builder: (ctx) => _FoodEditDialog(initial: food));
    if (data == null || !mounted) return;
    try {
      await _s!.health.saveCustomFood(
        id: food.id,
        name: data.name,
        brand: data.brand,
        kcalPer100g: data.kcal,
        proteinPer100g: data.protein,
        carbsPer100g: data.carbs,
        fatPer100g: data.fat,
        servingLabel: data.servingLabel,
        servingGrams: data.servingGrams,
      );
      _s!.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> deleteImpl(FoodOption food) async {
    if (food.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除自定义食物？')),
        content: Text('“${food.name}”${AppStrings.of(context).tr('将进入回收站；已有饮食记录保留营养快照不受影响。')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('删除'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _s!.health.deleteCustomFood(food.id!);
    _s!.notifyChanged();
  }
}
