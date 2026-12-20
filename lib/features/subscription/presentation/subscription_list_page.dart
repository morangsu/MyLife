import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/money/money.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/subscription_repository.dart';
part 'subscription_list_page_actions.dart';
part 'subscription_list_page_sections.dart';

String cycleLabel(String cycle) {
  switch (cycle) {
    case 'weekly':
      return '每周';
    case 'monthly':
      return '每月';
    case 'quarterly':
      return '每季';
    case 'yearly':
      return '每年';
    default:
      return cycle;
  }
}

/// 订阅管理：到期仅提醒、绝不自动落账；只有用户确认续费才生成新的支出流水并推进下次扣费日。
class SubscriptionListPage extends StatefulWidget {
  const SubscriptionListPage({super.key});

  @override
  State<SubscriptionListPage> createState() => _SubscriptionListPageState();
}

class _SubscriptionListPageState extends State<SubscriptionListPage> {
  AppServices? _s;
  int _remindDays = AppSettingsService.defaultSubscriptionRemindDays;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _loadRemindDays(s);
    }
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _loadRemindDays(AppServices s) => SubscriptionListPageActions(this).loadRemindDaysImpl(s);
  Future<void> _editRemindDays() => SubscriptionListPageActions(this).editRemindDaysImpl();
  Future<void> _renew(SubscriptionView v) => SubscriptionListPageActions(this).renewImpl(v);
  Future<void> _cancel(SubscriptionView v) => SubscriptionListPageActions(this).cancelImpl(v);

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SubscriptionListPageSections(this).buildImpl(context);

  Widget _statsCard(PaperTheme t, SubscriptionStats stats) => SubscriptionListPageSections(this).statsCardImpl(t, stats);

  Widget _statItem(PaperTheme t, String label, String value) => SubscriptionListPageSections(this).statItemImpl(t, label, value);

  Widget _subscriptionCard(BuildContext context, PaperTheme t, SubscriptionView v) =>
      SubscriptionListPageSections(this).subscriptionCardImpl(context, t, v);
}
