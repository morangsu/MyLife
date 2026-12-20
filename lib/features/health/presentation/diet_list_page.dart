import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/health_models.dart';

/// 饮食记录列表：按日期查看、按餐次分组，支持前一天/后一天切换与记录/编辑。
class DietListPage extends StatefulWidget {
  const DietListPage({super.key});

  @override
  State<DietListPage> createState() => _DietListPageState();
}

class _DietListPageState extends State<DietListPage> {
  AppServices? _s;
  String _date = '';
  List<DietLog> _logs = const [];
  DietDaySummary? _summary;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      if (_date.isEmpty) {
        final q = GoRouterState.of(context).uri.queryParameters['date'];
        _date = (q != null && q.isNotEmpty) ? q : localDate(s.clock.now());
      }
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
    try {
      final res = await Future.wait<dynamic>([s.health.dietLogsForDate(_date), s.health.dietSummary(_date)]);
      if (!mounted) return;
      setState(() {
        _logs = res[0] as List<DietLog>;
        _summary = res[1] as DietDaySummary;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _jump(int days) {
    final p = _date.split('-');
    final dt = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]) + days);
    setState(() {
      _date = localDate(dt);
      _loading = true;
    });
    unawaited(_load());
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  Future<void> _openNew() async {
    await context.push('/health/diet/new?date=$_date');
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final sum = _summary ?? DietDaySummary(date: _date, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, entryCount: 0);
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(onPressed: _openNew, tooltip: AppStrings.of(context).tr('记录饮食'), child: const Icon(Icons.add)),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('饮食记录'),
              subtitle: _date,
              showBack: true,
              actions: [
                IconButton(onPressed: () => _jump(-1), icon: const Icon(Icons.chevron_left), tooltip: AppStrings.of(context).tr('前一天')),
                IconButton(onPressed: () => _jump(1), icon: const Icon(Icons.chevron_right), tooltip: AppStrings.of(context).tr('后一天')),
                IconButton(onPressed: () => context.push('/health/foods'), icon: const Icon(Icons.restaurant_menu_outlined), tooltip: AppStrings.of(context).tr('食物库')),
              ],
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                      children: [
                        PaperCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          color: t.colors.accentSoft,
                          child: Row(
                            children: [
                              Expanded(child: _stat(t, AppStrings.of(context).tr('摄入'), '${sum.kcal.round()}', AppStrings.of(context).tr('千卡'))),
                              Expanded(child: _stat(t, AppStrings.of(context).tr('蛋白质'), _fmt(sum.proteinG), 'g')),
                              Expanded(child: _stat(t, AppStrings.of(context).tr('碳水'), _fmt(sum.carbsG), 'g')),
                              Expanded(child: _stat(t, AppStrings.of(context).tr('脂肪'), _fmt(sum.fatG), 'g')),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_logs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 36),
                            child: EmptyState(
                              title: '$_date ${AppStrings.of(context).tr('还没有饮食记录')}',
                              hint: AppStrings.of(context).tr('记录吃了什么，内置常见食物 + 自定义食物，纯本地'),
                              icon: Icons.restaurant_outlined,
                              action: FilledButton(onPressed: _openNew, child: Text(AppStrings.of(context).tr('记录饮食'))),
                            ),
                          )
                        else ...[
                          for (final meal in mealTypes)
                            if (_logs.any((l) => l.mealType == meal)) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
                                child: Text('${mealTypeIconEmoji(meal)} ${mealTypeLabel(meal)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.colors.hint)),
                              ),
                              PaperCard(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                                child: Column(
                                  children: [
                                    for (final d in _logs.where((l) => l.mealType == meal))
                                      _DietRow(log: d, onTap: () async {
                                        await context.push('/health/diet/edit/${d.id}');
                                        if (mounted) unawaited(_load());
                                      }),
                                  ],
                                ),
                              ),
                            ],
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(PaperTheme t, String label, String value, String unit) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: t.colors.text2)),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(value, style: TextStyle(fontSize: 20, height: 1.0, fontWeight: FontWeight.w800, color: t.colors.accentStrong)),
            const SizedBox(width: 3),
            Padding(padding: const EdgeInsets.only(bottom: 1), child: Text(unit, style: TextStyle(fontSize: 10, color: t.colors.hint))),
          ]),
        ],
      );
}

class _DietRow extends StatelessWidget {
  const _DietRow({required this.log, required this.onTap});
  final DietLog log;
  final VoidCallback onTap;

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final parts = <String>[
      if (log.amountGrams != null) '${_fmt(log.amountGrams!)}g',
      if (log.kcal != null) '${AppStrings.of(context).tr('约')} ${log.kcal!.round()} ${AppStrings.of(context).tr('千卡')}',
      if (log.proteinG != null) '${AppStrings.of(context).tr('蛋白')} ${_fmt(log.proteinG!)}g',
      if (log.carbsG != null) '${AppStrings.of(context).tr('碳水')} ${_fmt(log.carbsG!)}g',
      if (log.fatG != null) '${AppStrings.of(context).tr('脂肪')} ${_fmt(log.fatG!)}g',
    ];
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34, height: 34,
              decoration: BoxDecoration(color: t.colors.surface2, borderRadius: BorderRadius.circular(11)),
              child: Icon(Icons.restaurant_outlined, size: 17, color: t.colors.text2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(log.foodName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                  if (parts.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(parts.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.colors.hint)),
                  ],
                  if (log.note != null && log.note!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(log.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.colors.text3)),
                  ],
                ],
              ),
            ),
            if (log.aiGenerated) Padding(padding: const EdgeInsets.only(left: 6), child: PaperBadge(label: 'AI', kind: BadgeKind.accent)),
          ],
        ),
      ),
    );
  }
}
