import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/food_catalog.dart';
import '../domain/health_models.dart';

/// 新建/编辑饮食记录：从本地食物库选择自动估算营养，或手动填写；保存快照式营养。
class DietEditPage extends StatefulWidget {
  const DietEditPage({super.key, this.id, this.initialDate});
  final int? id;
  final String? initialDate;

  @override
  State<DietEditPage> createState() => _DietEditPageState();
}

class _DietEditPageState extends State<DietEditPage> {
  AppServices? _s;
  final _nameCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _kcalCtrl = TextEditingController();
  final _proteinCtrl = TextEditingController();
  final _carbsCtrl = TextEditingController();
  final _fatCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  String _date = '';
  String _meal = 'lunch';
  int? _foodId;
  FoodOption? _selected;
  bool _loading = false;
  bool _loaded = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      if (!_loaded) {
        _loaded = true;
        if (widget.id == null) {
          _date = widget.initialDate ?? localDate(s.clock.now());
          _meal = _defaultMeal(s.clock.now().hour);
        } else {
          _loading = true;
          unawaited(_loadExisting(s));
        }
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose(); _amountCtrl.dispose(); _kcalCtrl.dispose(); _proteinCtrl.dispose();
    _carbsCtrl.dispose(); _fatCtrl.dispose(); _noteCtrl.dispose(); _tagsCtrl.dispose();
    super.dispose();
  }

  static String _defaultMeal(int hour) {
    if (hour < 10) return 'breakfast';
    if (hour < 15) return 'lunch';
    if (hour < 21) return 'dinner';
    return 'snack';
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  Future<void> _loadExisting(AppServices s) async {
    final log = await s.health.dietLogById(widget.id!);
    if (!mounted) return;
    if (log != null) {
      _date = log.localDate;
      _meal = log.mealType;
      _foodId = log.foodId;
      _selected = findBuiltinFoodByName(log.foodName);
      _nameCtrl.text = log.foodName;
      _amountCtrl.text = log.amountGrams == null ? '' : _fmt(log.amountGrams!);
      _kcalCtrl.text = log.kcal == null ? '' : _fmt(log.kcal!);
      _proteinCtrl.text = log.proteinG == null ? '' : _fmt(log.proteinG!);
      _carbsCtrl.text = log.carbsG == null ? '' : _fmt(log.carbsG!);
      _fatCtrl.text = log.fatG == null ? '' : _fmt(log.fatG!);
      _noteCtrl.text = log.note ?? '';
      _tagsCtrl.text = TagService.decode(log.tagsJson).join(', ');
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('记录不存在'))));
    }
    setState(() => _loading = false);
  }

  void _jumpDate(int days) {
    final p = _date.split('-');
    final dt = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]) + days);
    setState(() => _date = localDate(dt));
  }

  void _fillNutrition(FoodOption food, double grams) {
    if (food.kcalPer100g != null) _kcalCtrl.text = _fmt(food.kcalFor(grams)!);
    if (food.proteinPer100g != null) _proteinCtrl.text = _fmt(food.proteinFor(grams)!);
    if (food.carbsPer100g != null) _carbsCtrl.text = _fmt(food.carbsFor(grams)!);
    if (food.fatPer100g != null) _fatCtrl.text = _fmt(food.fatFor(grams)!);
  }

  void _onAmountChanged(String _) {
    final f = _selected;
    if (f == null) return;
    final g = double.tryParse(_amountCtrl.text.trim());
    if (g == null || g <= 0) return;
    _fillNutrition(f, g);
  }

  Future<void> _pickFood() async {
    final s = _s!;
    final food = await showModalBottomSheet<FoodOption>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FoodPickerSheet(s: s),
    );
    if (food == null || !mounted) return;
    final g = double.tryParse(_amountCtrl.text.trim()) ?? food.servingGrams ?? 100;
    setState(() {
      _selected = food;
      _foodId = food.id;
      _nameCtrl.text = food.name;
      _amountCtrl.text = _fmt(g);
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

  Future<void> _save() async {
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
      setState(() => _saving = true);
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
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _delete() async {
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

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    const numType = TextInputType.numberWithOptions(decimal: true);
    final selected = _selected;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: widget.id == null ? AppStrings.of(context).tr('记录饮食') : AppStrings.of(context).tr('编辑饮食'), subtitle: AppStrings.of(context).tr('本地估算参考'), showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : PageBody(
                      children: [
                        FormFieldBox(
                          label: AppStrings.of(context).tr('日期'),
                          child: PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Row(
                              children: [
                                IconButton(onPressed: () => _jumpDate(-1), icon: const Icon(Icons.chevron_left), tooltip: AppStrings.of(context).tr('前一天')),
                                Expanded(child: Center(child: Text(_date, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)))),
                                IconButton(onPressed: () => _jumpDate(1), icon: const Icon(Icons.chevron_right), tooltip: AppStrings.of(context).tr('后一天')),
                              ],
                            ),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('餐次'),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final m in mealTypes)
                                PaperPill(label: '${mealTypeIconEmoji(m)} ${mealTypeLabel(m)}', selected: _meal == m, onTap: () => setState(() => _meal = m)),
                            ],
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('从本地食物库选择（可选）'),
                          hint: selected == null ? AppStrings.of(context).tr('内置常见食物 + 自定义食物，不联网') : '每100g：${selected.kcalPer100g == null ? '—' : _fmt(selected.kcalPer100g!)} 千卡 · 蛋白 ${selected.proteinPer100g == null ? '—' : _fmt(selected.proteinPer100g!)}g · 碳水 ${selected.carbsPer100g == null ? '—' : _fmt(selected.carbsPer100g!)}g · 脂肪 ${selected.fatPer100g == null ? '—' : _fmt(selected.fatPer100g!)}g',
                          child: PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            onTap: _pickFood,
                            child: Row(
                              children: [
                                Icon(Icons.search, size: 17, color: t.colors.text3),
                                const SizedBox(width: 8),
                                Expanded(child: Text(selected?.name ?? AppStrings.of(context).tr('搜索并选择食物'), style: TextStyle(fontSize: 13.5, color: selected == null ? t.colors.hint : t.colors.text))),
                                Icon(Icons.chevron_right, size: 18, color: t.colors.text3),
                              ],
                            ),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('食物名称'),
                          child: TextField(controller: _nameCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：米饭（熟）')), onChanged: (_) => _selected = null),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('份量（克，可空）'),
                          hint: AppStrings.of(context).tr('选择食物后按份量自动估算营养；也可手动填写'),
                          child: TextField(controller: _amountCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 150')), onChanged: _onAmountChanged),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('热量（千卡，可空）'),
                          child: TextField(controller: _kcalCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 174'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('蛋白质（g，可空）'),
                          child: TextField(controller: _proteinCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 4')),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('碳水（g，可空）'),
                          child: TextField(controller: _carbsCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 39')),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('脂肪（g，可空）'),
                          child: TextField(controller: _fatCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 0.5')),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('备注（可空）'),
                          child: TextField(controller: _noteCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：食堂午饭'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('标签（逗号分隔）'),
                          child: TextField(controller: _tagsCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('饮食, 外食'))),
                        ),
                        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? AppStrings.of(context).tr('保存中…') : AppStrings.of(context).tr('保存'))),
                        if (widget.id != null) ...[
                          const SizedBox(height: 8),
                          TextButton(onPressed: _delete, child: Text(AppStrings.of(context).tr('删除记录'), style: TextStyle(color: t.colors.danger))),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoodPickerSheet extends StatefulWidget {
  const _FoodPickerSheet({required this.s});
  final AppServices s;

  @override
  State<_FoodPickerSheet> createState() => _FoodPickerSheetState();
}

class _FoodPickerSheetState extends State<_FoodPickerSheet> {
  List<FoodOption> _all = const [];
  bool _loading = true;
  String _q = '';
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await widget.s.health.listFoods();
    if (mounted) setState(() { _all = list; _loading = false; });
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final q = _q.trim().toLowerCase();
    final list = q.isEmpty ? _all : _all.where((f) => f.name.toLowerCase().contains(q) || (f.brand ?? '').toLowerCase().contains(q) || f.category.toLowerCase().contains(q)).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.78,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  Text(AppStrings.of(context).tr('选择食物'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.colors.text)),
                  const Spacer(),
                  TextButton(onPressed: () => context.push('/health/foods'), child: Text(AppStrings.of(context).tr('管理食物库'))),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                controller: _ctrl,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(hintText: AppStrings.of(context).tr('搜索食物名称/分类'), prefixIcon: Icon(Icons.search, size: 18)),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : list.isEmpty
                      ? EmptyState(title: AppStrings.of(context).tr('没有匹配的食物'), hint: AppStrings.of(context).tr('可在「管理食物库」添加自定义食物'), icon: Icons.search_off,)
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                          itemCount: list.length,
                          itemBuilder: (context, i) {
                            final f = list[i];
                            final meta = f.hasNutrition
                                ? '${f.category}${AppStrings.of(context).tr(' · 每100g ')}${f.kcalPer100g == null ? '—' : _fmt(f.kcalPer100g!)}${AppStrings.of(context).tr(' 千卡')}${f.servingLabel != null && f.servingGrams != null ? '${AppStrings.of(context).tr(' · ')}${f.servingLabel}${AppStrings.of(context).tr('约')}${_fmt(f.servingGrams!)}g' : ''}'
                                : '${f.category}${AppStrings.of(context).tr(' · 未填营养值')}';
                            return InkWell(
                              onTap: () => Navigator.pop(context, f),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(f.brand == null || f.brand!.isEmpty ? f.name : '${f.name} · ${f.brand}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                          const SizedBox(height: 2),
                                          Text(meta, style: TextStyle(fontSize: 11.5, color: t.colors.hint)),
                                        ],
                                      ),
                                    ),
                                    if (f.builtin) PaperBadge(label: AppStrings.of(context).tr('内置')) else PaperBadge(label: AppStrings.of(context).tr('自定义')),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
