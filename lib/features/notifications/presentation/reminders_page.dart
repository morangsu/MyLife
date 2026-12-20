import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// T-04 / G-07 通知与权限：通知权限、精确提醒（降级说明）、立即检查到期提醒。
class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  AppServices? _s;
  bool? _notificationsEnabled;
  bool? _exactAllowed;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    final n = _s!.notifications;
    await n.init();
    final enabled = await n.notificationsEnabled();
    final exact = await n.canScheduleExact();
    if (mounted) {
      setState(() {
        _notificationsEnabled = enabled;
        _exactAllowed = exact;
      });
    }
  }

  Future<void> _requestNotifications() async {
    setState(() => _busy = true);
    final granted = await _s!.notifications.requestNotificationsPermission();
    await _refreshStatus();
    if (mounted) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(granted ? AppStrings.of(context).tr('通知权限已允许') : AppStrings.of(context).tr('未获得通知权限，提醒将不会显示'))));
    }
  }

  Future<void> _requestExact() async {
    setState(() => _busy = true);
    final granted = await _s!.notifications.requestExactAlarmPermission();
    await _refreshStatus();
    if (mounted) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(granted ? AppStrings.of(context).tr('已允许精确提醒') : AppStrings.of(context).tr('未授权，将降级为非精确调度'))));
    }
  }

  Future<void> _checkNow() async {
    setState(() => _busy = true);
    try {
      final events = await _s!.reminders.runCatchUp();
      _s!.notifyChanged();
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(events.isEmpty ? AppStrings.of(context).tr('暂无到期提醒') : '${AppStrings.of(context).tr('触发 ')}${events.length}${AppStrings.of(context).tr(' 条提醒：')}${events.map((e) => e.title).toSet().join('、')}'),
        ));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppStrings.of(context).tr('检查失败：')}$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('通知与权限'), subtitle: AppStrings.of(context).tr('提醒能否送达取决于系统授权'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(AppStrings.of(context).tr('通知权限'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                            _statusBadge(_notificationsEnabled),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(AppStrings.of(context).tr('用于待办、账单、订阅、预算提醒（POST_NOTIFICATIONS，Android 13+）。拒绝后所有提醒不显示。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _busy ? null : _requestNotifications,
                          child: Text(AppStrings.of(context).tr('允许通知')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(AppStrings.of(context).tr('精确提醒（Android 12+）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                            _statusBadge(_exactAllowed),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(AppStrings.of(context).tr('未授权时自动降级为非精确调度，可能延迟数分钟到数十分钟；文案不承诺“准点”。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: _busy ? null : _requestExact,
                          child: Text(AppStrings.of(context).tr('允许精确提醒')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.of(context).tr('提醒规则'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 6),
                        Text('· 待办：到期时提醒一次；改截止日会重置提醒\n· 信用卡：到期前 N 天 09:00 提醒一次；改到期日重置\n· 订阅：续费日提醒一次，不会自动记账\n· 预算：接近 80% / 超支各提醒一次；改上限重置\n· 长期不打开 App 时，下次启动 catchUp 补提醒（可能延迟）', style: TextStyle(fontSize: 12, height: 1.8, color: t.colors.hint)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.of(context).tr('周期任务（WorkManager）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 4),
                        Text(AppStrings.of(context).tr('每约 15 分钟尝试一次补算（系统省电模式下会被延后，不保证准点）。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _checkNow,
                          icon: const Icon(Icons.refresh, size: 16),
                          label: Text(AppStrings.of(context).tr('立即检查到期提醒（catchUp）')),
                        ),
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

  Widget _statusBadge(bool? value) {
    if (value == null) return PaperBadge(label: AppStrings.of(context).tr('检查中…'));
    return value ? PaperBadge(label: AppStrings.of(context).tr('已允许'), kind: BadgeKind.ok) : PaperBadge(label: AppStrings.of(context).tr('未授权'), kind: BadgeKind.warn);
  }
}
