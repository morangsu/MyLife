import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/repayment_repository.dart';
part 'repayment_detail_page_actions.dart';
part 'repayment_detail_page_sections.dart';

/// R-02 回本详情：金额 A、模式、已回本 S(k)、剩余、每期计划与使用日志；打卡/编辑金额/取消。
class RepaymentDetailPage extends StatefulWidget {
  const RepaymentDetailPage({super.key, required this.id});

  final int id;

  @override
  State<RepaymentDetailPage> createState() => _RepaymentDetailPageState();
}

class _RepaymentDetailPageState extends State<RepaymentDetailPage> {
  AppServices? _s;
  Future<_DetailData?>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = _load(s);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _load(_s!);
      setState(() {
        _future = next;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<_DetailData?> _load(AppServices s) => RepaymentDetailPageActions(this).loadImpl(s);
  Future<void> _checkIn() => RepaymentDetailPageActions(this).checkInImpl();
  Future<void> _editAmount(RepayableView view) => RepaymentDetailPageActions(this).editAmountImpl(view);
  Future<void> _cancel() => RepaymentDetailPageActions(this).cancelImpl();

  @override
  Widget build(BuildContext context) => RepaymentDetailPageSections(this).buildImpl(context);
}

class _DetailData {
  final RepayableView view;
  final List<dynamic> logs;
  const _DetailData({required this.view, required this.logs});
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'done':
        return PaperBadge(label: AppStrings.of(context).tr('已完成'), kind: BadgeKind.ok);
      case 'cancelled':
        return PaperBadge(label: AppStrings.of(context).tr('已取消'));
      default:
        return PaperBadge(label: AppStrings.of(context).tr('进行中'), kind: BadgeKind.accent);
    }
  }
}
