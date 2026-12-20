import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/food_catalog.dart';

/// 本地食物库：内置常见食物（只读参考值）+ 自定义食物（增改软删）。纯本地，无网络查询。
class FoodLibraryPage extends StatefulWidget {
  const FoodLibraryPage({super.key});

  @override
  State<FoodLibraryPage> createState() => _FoodLibraryPageState();
}

class _FoodLibraryPageState extends State<FoodLibraryPage> {
  AppServices? _s;
  List<FoodOption> _foods = const [];
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => unawaited(_load());

  Future<void> _load() async {
    final list = await _s!.health.listFoods();
    if (mounted) setState(() { _foods = list; _loading = false; });
  }

  static String _fmt(double? v) => v == null ? '—' : (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1));

  Future<void> _add() async {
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

  Future<void> _edit(FoodOption food) async {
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

  Future<void> _delete(FoodOption food) async {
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

  Widget _foodRow(PaperTheme t, FoodOption f, {Widget? trailing, VoidCallback? onTap}) {
    final meta = '${f.category} · 每100g：${_fmt(f.kcalPer100g)} 千卡 · 蛋白 ${_fmt(f.proteinPer100g)}g · 碳水 ${_fmt(f.carbsPer100g)}g · 脂肪 ${_fmt(f.fatPer100g)}g';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.brand == null || f.brand!.isEmpty ? f.name : '${f.name} · ${f.brand}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: t.colors.text)),
                  const SizedBox(height: 2),
                  Text(meta, style: TextStyle(fontSize: 11, color: t.colors.hint)),
                  if (f.servingLabel != null && f.servingGrams != null) ...[
                    const SizedBox(height: 1),
                    Text('参考份量：${f.servingLabel} ≈ ${_fmt(f.servingGrams)}g', style: TextStyle(fontSize: 11, color: t.colors.text3)),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final custom = _foods.where((f) => !f.builtin).toList();
    final builtin = _foods.where((f) => f.builtin).toList();
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(onPressed: _add, tooltip: AppStrings.of(context).tr('新增自定义食物'), child: const Icon(Icons.add)),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('食物库'), subtitle: AppStrings.of(context).tr('内置参考值（估算）+ 自定义食物 · 纯本地'), showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                      children: [
                        Text(AppStrings.of(context).tr('内置食物为常见参考值（每100g，估算），不可修改；可新增自己的自定义食物，或直接在记录饮食时手动填写。'), style: TextStyle(fontSize: 11.5, height: 1.6, color: t.colors.hint)),
                        const SizedBox(height: 14),
                        Text('${AppStrings.of(context).tr('我的自定义食物（')}${custom.length}）', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text2)),
                        const SizedBox(height: 6),
                        if (custom.isEmpty)
                          Text(AppStrings.of(context).tr('还没有自定义食物，点右下角 + 新增'), style: TextStyle(fontSize: 12, color: t.colors.hint))
                        else
                          PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            child: Column(
                              children: [
                                for (final f in custom)
                                  _foodRow(t, f,
                                    onTap: () => _edit(f),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(onPressed: () => _edit(f), icon: const Icon(Icons.edit_outlined, size: 18), tooltip: AppStrings.of(context).tr('编辑')),
                                        IconButton(onPressed: () => _delete(f), icon: Icon(Icons.delete_outline, size: 18, color: t.colors.danger), tooltip: AppStrings.of(context).tr('删除')),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        Text('${AppStrings.of(context).tr('内置参考食物（')}${builtin.length}）', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text2)),
                        const SizedBox(height: 6),
                        PaperCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          child: Column(children: [for (final f in builtin) _foodRow(t, f)]),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoodFormData {
  final String name;
  final String? brand;
  final double? kcal;
  final double? protein;
  final double? carbs;
  final double? fat;
  final String? servingLabel;
  final double? servingGrams;
  const _FoodFormData({required this.name, this.brand, this.kcal, this.protein, this.carbs, this.fat, this.servingLabel, this.servingGrams});
}

class _FoodEditDialog extends StatefulWidget {
  const _FoodEditDialog({this.initial});
  final FoodOption? initial;

  @override
  State<_FoodEditDialog> createState() => _FoodEditDialogState();
}

class _FoodEditDialogState extends State<_FoodEditDialog> {
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _servingLabel = TextEditingController();
  final _servingGrams = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    final f = widget.initial;
    String fmt(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1));
    if (f != null) {
      _name.text = f.name;
      _brand.text = f.brand ?? '';
      _kcal.text = fmt(f.kcalPer100g);
      _protein.text = fmt(f.proteinPer100g);
      _carbs.text = fmt(f.carbsPer100g);
      _fat.text = fmt(f.fatPer100g);
      _servingLabel.text = f.servingLabel ?? '';
      _servingGrams.text = fmt(f.servingGrams);
    }
  }

  @override
  void dispose() {
    _name.dispose(); _brand.dispose(); _kcal.dispose(); _protein.dispose(); _carbs.dispose(); _fat.dispose();
    _servingLabel.dispose(); _servingGrams.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController c, String label) {
    final s = c.text.trim();
    if (s.isEmpty) return null;
    final v = double.tryParse(s);
    if (v == null || v < 0) throw FormatException('$label 请输入非负数字');
    return v;
  }

  void _submit() {
    try {
      final name = _name.text.trim();
      if (name.isEmpty) throw const FormatException('食物名称不能为空');
      final servingGrams = _parse(_servingGrams, '参考份量');
      if (servingGrams != null && servingGrams <= 0) throw const FormatException('参考份量需大于 0');
      Navigator.pop(context, _FoodFormData(
        name: name,
        brand: _brand.text.trim().isEmpty ? null : _brand.text.trim(),
        kcal: _parse(_kcal, '热量'),
        protein: _parse(_protein, '蛋白质'),
        carbs: _parse(_carbs, '碳水'),
        fat: _parse(_fat, '脂肪'),
        servingLabel: _servingLabel.text.trim().isEmpty ? null : _servingLabel.text.trim(),
        servingGrams: servingGrams,
      ));
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    const numType = TextInputType.numberWithOptions(decimal: true);
    Widget field(String label, TextEditingController c, [String? hint]) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(controller: c, keyboardType: label.contains('克') || label.contains('热量') || label.contains('蛋白') || label.contains('碳水') || label.contains('脂肪') ? numType : TextInputType.text, decoration: InputDecoration(labelText: label, hintText: hint)),
    );
    return AlertDialog(
      title: Text(widget.initial == null ? AppStrings.of(context).tr('新增自定义食物') : AppStrings.of(context).tr('编辑自定义食物')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field(AppStrings.of(context).tr('名称'), _name, AppStrings.of(context).tr('例如：自制鸡胸肉沙拉')),
            field(AppStrings.of(context).tr('品牌（可空）'), _brand),
            field(AppStrings.of(context).tr('热量（千卡/100g）'), _kcal, AppStrings.of(context).tr('例如 150')),
            field(AppStrings.of(context).tr('蛋白质（g/100g）'), _protein),
            field(AppStrings.of(context).tr('碳水（g/100g）'), _carbs),
            field(AppStrings.of(context).tr('脂肪（g/100g）'), _fat),
            field(AppStrings.of(context).tr('参考份量名称（可空）'), _servingLabel, AppStrings.of(context).tr('例如 1份')),
            field(AppStrings.of(context).tr('参考份量克数（可空）'), _servingGrams, AppStrings.of(context).tr('例如 150')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_error!, style: const TextStyle(fontSize: 12, color: Colors.red))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(AppStrings.of(context).tr('取消'))),
        FilledButton(onPressed: _submit, child: Text(AppStrings.of(context).tr('保存'))),
      ],
    );
  }
}
