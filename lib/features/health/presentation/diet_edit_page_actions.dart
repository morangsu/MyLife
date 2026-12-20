part of 'diet_edit_page.dart';

/// 饮食编辑页：加载/日期切换/营养填充/选食物/保存/删除等状态动作（从页面拆出）。
extension DietEditPageActions on _DietEditPageState {
  Future<void> loadExistingImpl(AppServices s) async {
    final log = await s.health.dietLogById(widget.id!);
    if (!mounted) return;
    if (log != null) {
      _date = log.localDate;
      _meal = log.mealType;
      _foodId = log.foodId;
      _selected = findBuiltinFoodByName(log.foodName);
      _nameCtrl.text = log.foodName;
      _amountCtrl.text = log.amountGrams == null ? '' : _DietEditPageState._fmt(log.amountGrams!);
      _kcalCtrl.text = log.kcal == null ? '' : _DietEditPageState._fmt(log.kcal!);
      _proteinCtrl.text = log.proteinG == null ? '' : _DietEditPageState._fmt(log.proteinG!);
      _carbsCtrl.text = log.carbsG == null ? '' : _DietEditPageState._fmt(log.carbsG!);
      _fatCtrl.text = log.fatG == null ? '' : _DietEditPageState._fmt(log.fatG!);
      _noteCtrl.text = log.note ?? '';
      _tagsCtrl.text = TagService.decode(log.tagsJson).join(', ');
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('记录不存在'))));
    }
    applyState(() => _loading = false);
  }

  void jumpDateImpl(int days) {
    final p = _date.split('-');
    final dt = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]) + days);
    applyState(() => _date = localDate(dt));
  }

  void fillNutritionImpl(FoodOption food, double grams) {
    if (food.kcalPer100g != null) _kcalCtrl.text = _DietEditPageState._fmt(food.kcalFor(grams)!);
    if (food.proteinPer100g != null) _proteinCtrl.text = _DietEditPageState._fmt(food.proteinFor(grams)!);
    if (food.carbsPer100g != null) _carbsCtrl.text = _DietEditPageState._fmt(food.carbsFor(grams)!);
    if (food.fatPer100g != null) _fatCtrl.text = _DietEditPageState._fmt(food.fatFor(grams)!);
  }

  void onAmountChangedImpl(String _) {
    final f = _selected;
    if (f == null) return;
    final g = double.tryParse(_amountCtrl.text.trim());
    if (g == null || g <= 0) return;
    _fillNutrition(f, g);
  }

  Future<void> pickFoodImpl() async {
    final s = _s!;
    final food = await showModalBottomSheet<FoodOption>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FoodPickerSheet(s: s),
    );
    if (food == null || !mounted) return;
    final g = double.tryParse(_amountCtrl.text.trim()) ?? food.servingGrams ?? 100;
    applyState(() {
      _selected = food;
      _foodId = food.id;
      _nameCtrl.text = food.name;
      _amountCtrl.text = _DietEditPageState._fmt(g);
      _fillNutrition(food, g);
    });
  }

  double? _optDouble(TextEditingController c, String label) {
    final raw = c.text.trim();
    if (raw.isEmpty) return null;
    final v = double.tryParse(raw);
    if (v == null) throw FormatException('$label${AppStrings.of(context).tr(' 请输入数字')}');
    if (v < 0) throw FormatException('$label${AppStrings.of(context).tr(' 不能为负数')}');
    return v;
  }

  Future<void> saveImpl() async {
    if (_saving) return;
    final s = _s!;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('食物名称不能为空'))));
      return;
    }
    try {
      final amount = _optDouble(_amountCtrl, AppStrings.of(context).tr('份量'));
      final kcal = _optDouble(_kcalCtrl, AppStrings.of(context).tr('热量'));
      final protein = _optDouble(_proteinCtrl, AppStrings.of(context).tr('蛋白质'));
      final carbs = _optDouble(_carbsCtrl, AppStrings.of(context).tr('碳水'));
      final fat = _optDouble(_fatCtrl, AppStrings.of(context).tr('脂肪'));
      final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
      applyState(() => _saving = true);
      if (widget.id == null) {
        await s.health.createDietLog(
          localDate: _date,
          mealType: _meal,
          foodId: _foodId,
          foodName: name,
          amountGrams: amount,
          kcal: kcal,
          proteinG: protein,
          carbsG: carbs,
          fatG: fat,
          note: note,
          tags: tags,
        );
      } else {
        await s.health.updateDietLog(
          widget.id!,
          localDate: _date,
          mealType: _meal,
          foodId: _foodId,
          foodName: name,
          amountGrams: amount,
          kcal: kcal,
          proteinG: protein,
          carbsG: carbs,
          fatG: fat,
          note: note,
          tags: tags,
        );
      }
      s.notifyChanged();
      if (mounted && context.canPop()) context.pop();
    } catch (e) {
      if (mounted) {
        applyState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> deleteImpl() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除饮食记录？')),
        content: Text(AppStrings.of(context).tr('记录将进入回收站，可在回收站恢复。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('删除'))),
        ],
      ),
    );
    if (ok != true) return;
    await s.health.softDeleteDietLog(widget.id!);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }
}
