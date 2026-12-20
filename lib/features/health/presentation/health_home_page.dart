import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/health_models.dart';

/// 健康概览：今日摄入/运动、7 日汇总、快捷入口。所有数值为本地记录/估算，仅供参考。
class HealthHomePage extends StatefulWidget {
  const HealthHomePage({super.key});

  @override
  State<HealthHomePage> createState() => _HealthHomePageState();
}

class _HealthHomePageState extends State<HealthHomePage> {
  AppServices? _s;
  HealthTargets _targets = const HealthTargets();
  DietDaySummary? _diet;
  ExerciseDaySummary? _exercise;
  List<HealthDaySummary> _week = const [];
  bool _loading = true;
  String _today = '';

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
    final s = _s!;
    final now = s.clock.now();
    final today = localDate(now);
    try {
      final results = await Future.wait<dynamic>([
        s.health.loadTargets(),
        s.health.dietSummary(today),
        s.health.exerciseSummary(today),
        s.health.weeklySummaries(now),
      ]);
      if (!mounted) return;
      setState(() {
        _targets = results[0] as HealthTargets;
        _diet = results[1] as DietDaySummary;
        _exercise = results[2] as ExerciseDaySummary;
        _week = results[3] as List<HealthDaySummary>;
        _today = today;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  Widget _macroLine(String label, double consumed, double? target) {
    final t = PaperTheme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppStrings.of(context).tr(label), style: TextStyle(fontSize: 10.5, color: t.colors.hint)),
          const SizedBox(height: 2),
          Text(
            target == null || target <= 0 ? '${_fmt(consumed)} g' : '${_fmt(consumed)} / ${_fmt(target)} g',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.text),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final l10n = AppStrings.of(context);
    final diet = _diet ?? const DietDaySummary(date: '', kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, entryCount: 0);
    final ex = _exercise ?? const ExerciseDaySummary(date: '', minutes: 0, kcal: 0, entryCount: 0);
    final progress = _targets.targetKcal <= 0 ? 0.0 : (diet.kcal / _targets.targetKcal).clamp(0.0, 1.0);
    final weekWithFood = _week.where((d) => d.diet.entryCount > 0).toList();
    final avgKcal = weekWithFood.isEmpty ? 0.0 : weekWithFood.fold<double>(0, (a, d) => a + d.diet.kcal) / weekWithFood.length;
    final totalExerciseMin = _week.fold<int>(0, (a, d) => a + d.exercise.minutes);
    final onTargetDays = weekWithFood.where((d) => d.diet.kcal <= _targets.targetKcal).length;
    final bmi = _targets.bmi;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: l10n.tr('健康'),
              subtitle: _today.isEmpty ? l10n.tr('饮食与运动 · 本地记录') : '$_today · ${l10n.tr('饮食与运动')}',
              showBack: true,
              actions: [
                IconButton(onPressed: () => context.push('/health/foods'), icon: const Icon(Icons.restaurant_menu_outlined), tooltip: l10n.tr('食物库')),
                IconButton(onPressed: () => context.push('/health/settings'), icon: const Icon(Icons.tune), tooltip: l10n.tr('目标与体重设置')),
              ],
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : PageBody(
                      children: [
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(l10n.tr('今日摄入'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.accentStrong))),
                                  Text('${l10n.tr('目标')} ${_targets.targetKcal} ${l10n.tr('千卡')}', style: TextStyle(fontSize: 11.5, color: t.colors.text2)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('${diet.kcal.round()}', style: TextStyle(fontSize: 34, height: 1.0, fontWeight: FontWeight.w800, color: t.colors.accentStrong)),
                                  const SizedBox(width: 6),
                                  Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('${l10n.tr('千卡')} · ${diet.entryCount} ${l10n.tr('条记录')}', style: TextStyle(fontSize: 11.5, color: t.colors.text2))),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Semantics(
                                label: '今日热量进度：${diet.kcal.round()} / ${_targets.targetKcal} 千卡',
                                child: PaperProgress(value: progress),
                              ),
                              const SizedBox(height: 10),
                              Row(children: [
                                _macroLine('蛋白质', diet.proteinG, _targets.targetProteinG),
                                _macroLine('碳水', diet.carbsG, _targets.targetCarbsG),
                                _macroLine('脂肪', diet.fatG, _targets.targetFatG),
                              ]),
                              const SizedBox(height: 12),
                              Container(height: 1, color: t.colors.border),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Icon(Icons.directions_run_outlined, size: 17, color: t.colors.accentStrong),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text('${l10n.tr('今日运动')} ${ex.minutes} ${l10n.tr('分钟')} · ${l10n.tr('约')} ${ex.kcal.round()} ${l10n.tr('千卡')} · ${ex.entryCount} ${l10n.tr('条')}', style: TextStyle(fontSize: 12.5, color: t.colors.text))),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(onPressed: () => context.push('/health/diet/new'), icon: const Icon(Icons.restaurant_outlined, size: 17), label: Text(l10n.tr('记录饮食'))),
                                  FilledButton.icon(onPressed: () => context.push('/health/exercise/new'), icon: const Icon(Icons.directions_run_outlined, size: 17), label: Text(l10n.tr('记录运动'))),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: OutlinedButton.icon(onPressed: () => context.push('/health/diet'), icon: const Icon(Icons.list_alt_outlined, size: 17), label: Text(l10n.tr('饮食明细')))),
                            const SizedBox(width: 10),
                            Expanded(child: OutlinedButton.icon(onPressed: () => context.push('/health/exercise'), icon: const Icon(Icons.fitness_center_outlined, size: 17), label: Text(l10n.tr('运动明细')))),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(l10n.tr('近 7 天'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text2)),
                        const SizedBox(height: 8),
                        PaperCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Column(
                            children: [
                              for (final d in _week.reversed)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 7),
                                  child: Row(
                                    children: [
                                      SizedBox(width: 48, child: Text(d.date.length >= 10 ? d.date.substring(5) : d.date, style: TextStyle(fontSize: 12, color: t.colors.text2))),
                                      Expanded(child: Text('${l10n.tr('摄入')} ${d.diet.kcal.round()} ${l10n.tr('千卡')}', style: TextStyle(fontSize: 12, color: t.colors.text))),
                                      Text('${l10n.tr('运动')} ${d.exercise.minutes} ${l10n.tr('分钟')}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Semantics(
                          container: true,
                          label: '近 7 天概览：有饮食记录 ${weekWithFood.length} 天，日均摄入 ${avgKcal.round()} 千卡，运动合计 $totalExerciseMin 分钟，热量未超目标 $onTargetDays 天',
                          child: PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l10n.tr('近 7 天概览'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.colors.text2)),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 18,
                                  runSpacing: 8,
                                  children: [
                                    Text('${l10n.tr('有饮食记录')} ${weekWithFood.length} ${l10n.tr('天')} · ${l10n.tr('日均')} ${avgKcal.round()} ${l10n.tr('千卡')}', style: TextStyle(fontSize: 12, color: t.colors.text)),
                                    Text('${l10n.tr('运动合计')} $totalExerciseMin ${l10n.tr('分钟')}', style: TextStyle(fontSize: 12, color: t.colors.text)),
                                    Text('${l10n.tr('热量未超目标')} $onTargetDays ${l10n.tr('天')}', style: TextStyle(fontSize: 12, color: t.colors.text)),
                                  ],
                                ),
                                if (bmi != null) ...[
                                  const SizedBox(height: 10),
                                  Text('BMI ${bmi.toStringAsFixed(1)} · ${l10n.tr(bmiCategory(bmi))}${l10n.tr('（按中国成人参考范围，仅参考）')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colors.accentStrong)),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(l10n.tr('数值为本地记录与粗略估算（食物参考值、MET×体重×时长），仅供参考，不构成医疗或营养建议。所有健康数据仅保存在本机，并随加密备份/云同步整体处理。'), style: TextStyle(fontSize: 11, height: 1.6, color: t.colors.hint)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}