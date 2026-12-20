import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/exercise_catalog.dart';

/// 新建/编辑运动记录：内置运动预设（MET 参考值）+ 时长 × 体重估算消耗，可手动覆盖。
class ExerciseEditPage extends StatefulWidget {
  const ExerciseEditPage({super.key, this.id, this.initialDate});
  final int? id;
  final String? initialDate;

  @override
  State<ExerciseEditPage> createState() => _ExerciseEditPageState();
}

class _ExerciseEditPageState extends State<ExerciseEditPage> {
  AppServices? _s;
  final _nameCtrl = TextEditingController();
  final _durCtrl = TextEditingController();
  final _metCtrl = TextEditingController();
  final _kcalCtrl = TextEditingController();
  final _distCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  String _date = '';
  String? _category;
  ExercisePreset? _preset;
  double _weightKg = 60;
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
        _date = widget.initialDate ?? localDate(s.clock.now());
        if (widget.id != null) _loading = true;
        unawaited(_init(s));
      }
    }
  }

  Future<void> _init(AppServices s) async {
    final targets = await s.health.loadTargets();
    _weightKg = targets.weightKg;
    if (widget.id != null) {
      final log = await s.health.exerciseLogById(widget.id!);
      if (!mounted) return;
      if (log != null) {
        _date = log.localDate;
        _category = log.category;
        _preset = exercisePresetByName(log.activityName);
        _nameCtrl.text = log.activityName;
        _durCtrl.text = '${log.durationMin}';
        _metCtrl.text = log.met == null ? '' : _fmt(log.met!);
        _kcalCtrl.text = log.caloriesBurned == null ? '' : _fmt(log.caloriesBurned!);
        _distCtrl.text = log.distanceKm == null ? '' : _fmt(log.distanceKm!);
        _noteCtrl.text = log.note ?? '';
        _tagsCtrl.text = TagService.decode(log.tagsJson).join(', ');
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _nameCtrl.dispose(); _durCtrl.dispose(); _metCtrl.dispose(); _kcalCtrl.dispose();
    _distCtrl.dispose(); _noteCtrl.dispose(); _tagsCtrl.dispose();
    super.dispose();
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  void _jumpDate(int days) {
    final p = _date.split('-');
    final dt = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]) + days);
    setState(() => _date = localDate(dt));
  }

  void _recalcKcal() {
    final dur = int.tryParse(_durCtrl.text.trim());
    final met = double.tryParse(_metCtrl.text.trim());
    if (dur == null || dur <= 0 || met == null || met <= 0) return;
    final kcal = estimateCaloriesBurned(met: met, weightKg: _weightKg, minutes: dur);
    _kcalCtrl.text = _fmt(kcal);
  }

  void _selectPreset(ExercisePreset p) {
    setState(() {
      _preset = p;
      _category = p.category;
      _nameCtrl.text = p.name;
      _metCtrl.text = _fmt(p.met);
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

  Future<void> _save() async {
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
      setState(() => _saving = true);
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

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    const numType = TextInputType.numberWithOptions(decimal: true);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: widget.id == null ? AppStrings.of(context).tr('记录运动') : AppStrings.of(context).tr('编辑运动'), subtitle: AppStrings.of(context).tr('本地估算参考'), showBack: true),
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
                          label: AppStrings.of(context).tr('常见运动（点击自动填入 MET）'),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final p in exercisePresets)
                                PaperPill(label: p.name, selected: _preset?.name == p.name, onTap: () => _selectPreset(p)),
                            ],
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('运动名称'),
                          child: TextField(controller: _nameCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：跑步')), onChanged: (_) => setState(() => _preset = null)),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('时长（分钟）'),
                          child: TextField(controller: _durCtrl, keyboardType: numType, decoration: const InputDecoration(hintText: '30'), onChanged: (_) => _recalcKcal()),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('MET（可空；内置预设自动填入）'),
                          hint: '${AppStrings.of(context).tr('估算消耗 = MET × 体重(')}${_fmt(_weightKg)}${AppStrings.of(context).tr('kg) × 时长(小时)，可在健康设置修改体重')}',
                          child: TextField(controller: _metCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 8.0')), onChanged: (_) => _recalcKcal()),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('估算消耗（千卡，可手动修改）'),
                          child: TextField(controller: _kcalCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 240'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('距离（公里，可空）'),
                          child: TextField(controller: _distCtrl, keyboardType: numType, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如 5.0'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('备注（可空）'),
                          child: TextField(controller: _noteCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：夜跑，感觉不错'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('标签（逗号分隔）'),
                          child: TextField(controller: _tagsCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('运动, 夜跑'))),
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
