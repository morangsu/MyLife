import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/health_models.dart';

/// 健康目标与体重设置：体重用于 MET 运动消耗估算；目标用于健康页进度。
class HealthSettingsPage extends StatefulWidget {
  const HealthSettingsPage({super.key});

  @override
  State<HealthSettingsPage> createState() => _HealthSettingsPageState();
}

class _HealthSettingsPageState extends State<HealthSettingsPage> {
  AppServices? _s;
  final _weight = TextEditingController();
  final _height = TextEditingController();
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  bool _loading = true;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      if (!_loaded) {
        _loaded = true;
        _load(s);
      }
    }
  }

  Future<void> _load(AppServices s) async {
    final t = await s.health.loadTargets();
    if (!mounted) return;
    String fmt(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1));
    _weight.text = fmt(t.weightKg);
    _height.text = fmt(t.heightCm);
    _kcal.text = '${t.targetKcal}';
    _protein.text = fmt(t.targetProteinG);
    _carbs.text = fmt(t.targetCarbsG);
    _fat.text = fmt(t.targetFatG);
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _weight.dispose();
    _height.dispose();
    _kcal.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  double? _opt(TextEditingController c) {
    final s = c.text.trim();
    if (s.isEmpty) return null;
    final v = double.tryParse(s);
    if (v == null) throw const FormatException('请输入数字');
    return v;
  }

  Future<void> _save() async {
    final s = _s!;
    try {
      final weight = double.tryParse(_weight.text.trim());
      final kcal = int.tryParse(_kcal.text.trim());
      if (weight == null) throw const FormatException('体重请输入数字');
      if (kcal == null) throw const FormatException('每日热量目标请输入整数');
      final height = _opt(_height);
      await s.health.saveTargets(HealthTargets(
        weightKg: weight,
        heightCm: height,
        targetKcal: kcal,
        targetProteinG: _opt(_protein),
        targetCarbsG: _opt(_carbs),
        targetFatG: _opt(_fat),
      ));
      s.notifyChanged();
      if (mounted && context.canPop()) context.pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final l10n = AppStrings.of(context);
    const numType = TextInputType.numberWithOptions(decimal: true);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: l10n.tr('健康设置'), subtitle: l10n.tr('目标与体重（仅本机）'), showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : PageBody(
                      children: [
                        FormFieldBox(
                          label: l10n.tr('体重（kg，用于运动消耗估算）'),
                          hint: l10n.tr('采用 MET × 体重 × 时长粗略估算，仅供参考'),
                          child: TextField(controller: _weight, keyboardType: numType, decoration: const InputDecoration(hintText: '60')),
                        ),
                        FormFieldBox(
                          label: l10n.tr('身高（cm，可空，用于 BMI 参考）'),
                          hint: l10n.tr('填写后才显示 BMI；仅按中国成人 BMI 参考范围提示'),
                          child: TextField(controller: _height, keyboardType: numType, decoration: const InputDecoration(hintText: '例如 170')),
                        ),
                        FormFieldBox(
                          label: l10n.tr('每日热量目标（千卡）'),
                          child: TextField(controller: _kcal, keyboardType: numType, decoration: const InputDecoration(hintText: '2000')),
                        ),
                        FormFieldBox(
                          label: l10n.tr('蛋白质目标（g，可空）'),
                          child: TextField(controller: _protein, keyboardType: numType, decoration: const InputDecoration(hintText: '例如 100')),
                        ),
                        FormFieldBox(
                          label: l10n.tr('碳水目标（g，可空）'),
                          child: TextField(controller: _carbs, keyboardType: numType, decoration: const InputDecoration(hintText: '例如 250')),
                        ),
                        FormFieldBox(
                          label: l10n.tr('脂肪目标（g，可空）'),
                          child: TextField(controller: _fat, keyboardType: numType, decoration: const InputDecoration(hintText: '例如 60')),
                        ),
                        FilledButton(onPressed: _save, child: Text(l10n.tr('保存'))),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}