part of 'exercise_edit_page.dart';

/// 运动编辑页：日期切换、消耗重算、预设选择、保存与删除等状态动作（从页面拆出）。
extension ExerciseEditPageActions on _ExerciseEditPageState {
  void jumpDateImpl(int days) {
    final p = _date.split('-');
    final dt = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]) + days);
    applyState(() => _date = localDate(dt));
  }

  void recalcKcalImpl() {
    final dur = int.tryParse(_durCtrl.text.trim());
    final met = double.tryParse(_metCtrl.text.trim());
    if (dur == null || dur <= 0 || met == null || met <= 0) return;
    final kcal = estimateCaloriesBurned(met: met, weightKg: _weightKg, minutes: dur);
    _kcalCtrl.text = _ExerciseEditPageState._fmt(kcal);
  }

  void selectPresetImpl(ExercisePreset p) {
    applyState(() {
      _preset = p;
      _category = p.category;
      _nameCtrl.text = p.name;
      _metCtrl.text = _ExerciseEditPageState._fmt(p.met);
      _recalcKcal();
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('运动名称不能为空'))));
      return;
    }
    final dur = int.tryParse(_durCtrl.text.trim());
    if (dur == null || dur <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('运动时长请输入大于 0 的整数分钟'))));
      return;
    }
    try {
      final met = _optDouble(_metCtrl, 'MET');
      final kcal = _optDouble(_kcalCtrl, AppStrings.of(context).tr('消耗热量'));
      final dist = _optDouble(_distCtrl, AppStrings.of(context).tr('距离'));
      final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final note = _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim();
      applyState(() => _saving = true);
      if (widget.id == null) {
        await s.health.createExerciseLog(
          localDate: _date,
          activityName: name,
          category: _preset?.category ?? _category,
          durationMin: dur,
          met: met,
          caloriesBurned: kcal,
          distanceKm: dist,
          note: note,
          tags: tags,
        );
      } else {
        await s.health.updateExerciseLog(
          widget.id!,
          localDate: _date,
          activityName: name,
          category: _preset?.category ?? _category,
          durationMin: dur,
          met: met,
          caloriesBurned: kcal,
          distanceKm: dist,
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
        title: Text(AppStrings.of(context).tr('删除运动记录？')),
        content: Text(AppStrings.of(context).tr('记录将进入回收站，可在回收站恢复。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('删除'))),
        ],
      ),
    );
    if (ok != true) return;
    await s.health.softDeleteExerciseLog(widget.id!);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }
}
