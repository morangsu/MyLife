import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/health_models.dart';
part 'health_home_page_actions.dart';
part 'health_home_page_body.dart';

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

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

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

  Future<void> _load() => _HealthHomePageActions(this).loadImpl();

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  Widget _macroLine(String label, double consumed, double? target) =>
      _HealthHomePageBody(this).macroLineImpl(label, consumed, target);

  @override
  Widget build(BuildContext context) => _HealthHomePageBody(this).buildImpl(context);
}