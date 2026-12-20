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

/// 运动记录列表：按日期查看，支持前一天/后一天切换与记录/编辑。
class ExerciseListPage extends StatefulWidget {
  const ExerciseListPage({super.key});

  @override
  State<ExerciseListPage> createState() => _ExerciseListPageState();
}

class _ExerciseListPageState extends State<ExerciseListPage> {
  AppServices? _s;
  String _date = '';
  List<ExerciseLog> _logs = const [];
  ExerciseDaySummary? _summary;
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
      final res = await Future.wait<dynamic>([s.health.exerciseLogsForDate(_date), s.health.exerciseSummary(_date)]);
      if (!mounted) return;
      setState(() {
        _logs = res[0] as List<ExerciseLog>;
        _summary = res[1] as ExerciseDaySummary;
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

  Future<void> _openNew() async {
    await context.push('/health/exercise/new?date=$_date');
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final sum = _summary ?? ExerciseDaySummary(date: _date, minutes: 0, kcal: 0, entryCount: 0);
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(onPressed: _openNew, tooltip: AppStrings.of(context).tr('记录运动'), child: const Icon(Icons.add)),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('运动记录'),
              subtitle: _date,
              showBack: true,
              actions: [
                IconButton(onPressed: () => _jump(-1), icon: const Icon(Icons.chevron_left), tooltip: AppStrings.of(context).tr('前一天')),
                IconButton(onPressed: () => _jump(1), icon: const Icon(Icons.chevron_right), tooltip: AppStrings.of(context).tr('后一天')),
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
                              Expanded(child: _stat(t, AppStrings.of(context).tr('运动时长'), '${sum.minutes}', AppStrings.of(context).tr('分钟'))),
                              Expanded(child: _stat(t, AppStrings.of(context).tr('估算消耗'), '${sum.kcal.round()}', AppStrings.of(context).tr('千卡'))),
                              Expanded(child: _stat(t, AppStrings.of(context).tr('记录'), '${sum.entryCount}', AppStrings.of(context).tr('条'))),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_logs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 36),
                            child: EmptyState(
                              title: '$_date ${AppStrings.of(context).tr('还没有运动记录')}',
                              hint: AppStrings.of(context).tr('记录运动类型与时长，按 MET × 体重 × 时长估算消耗'),
                              icon: Icons.directions_run_outlined,
                              action: FilledButton(onPressed: _openNew, child: Text(AppStrings.of(context).tr('记录运动'))),
                            ),
                          )
                        else
                          PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            child: Column(
                              children: [
                                for (final e in _logs)
                                  _ExerciseRow(log: e, onTap: () async {
                                    await context.push('/health/exercise/edit/${e.id}');
                                    if (mounted) unawaited(_load());
                                  }),
                              ],
                            ),
                          ),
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
            Text(value, style: TextStyle(fontSize: 22, height: 1.0, fontWeight: FontWeight.w800, color: t.colors.accentStrong)),
            const SizedBox(width: 3),
            Padding(padding: const EdgeInsets.only(bottom: 1), child: Text(unit, style: TextStyle(fontSize: 10, color: t.colors.hint))),
          ]),
        ],
      );
}

class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({required this.log, required this.onTap});
  final ExerciseLog log;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final parts = <String>[
      '${log.durationMin} ${AppStrings.of(context).tr('分钟')}',
      if (log.caloriesBurned != null) '${AppStrings.of(context).tr('约')} ${log.caloriesBurned!.round()} ${AppStrings.of(context).tr('千卡')}',
      if (log.distanceKm != null) '${log.distanceKm} ${AppStrings.of(context).tr('公里')}',
      if (log.met != null) 'MET ${log.met}',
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
              child: Icon(Icons.directions_run_outlined, size: 17, color: t.colors.text2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(log.activityName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                  const SizedBox(height: 2),
                  Text(parts.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.colors.hint)),
                  if (log.note != null && log.note!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(log.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.colors.text3)),
                  ],
                ],
              ),
            ),
            if (log.aiGenerated) const Padding(padding: EdgeInsets.only(left: 6), child: PaperBadge(label: 'AI', kind: BadgeKind.accent)),
          ],
        ),
      ),
    );
  }
}
