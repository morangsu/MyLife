part of 'food_library_page.dart';

/// 食物库页：自定义食物编辑弹窗与表单数据（从页面拆出）。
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
