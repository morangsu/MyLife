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

  Future<void> _loadRemindDays(AppServices s) async {
    final d = await s.appSettings.subscriptionRemindDays();
    if (mounted) setState(() => _remindDays = d);
  }

  Future<void> _editRemindDays() async {
    final s = _s!;
    const choices = [0, 1, 3, 7, 14, 30];
    var selected = _remindDays;
    final saved = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(AppStrings.of(context).tr('订阅提醒提前天数')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppStrings.of(context).tr('在下次扣费日前多少天提醒（当天 9:00）'), style: TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final d in choices)
                  ChoiceChip(label: Text(d == 0 ? AppStrings.of(context).tr('当天') : '$d ${AppStrings.of(context).tr('天')}'), selected: selected == d, onSelected: (_) => setDlg(() => selected = d)),
              ]),
              const SizedBox(height: 10),
              Text('当前：${selected == 0 ? '扣费当天' : '提前 $selected 天'}（可选 0–60）', style: const TextStyle(fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('取消'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, selected), child: Text(AppStrings.of(context).tr('保存'))),
          ],
        ),
      ),
    );
    if (saved == null) return;
    try {
      await s.appSettings.setSubscriptionRemindDays(saved);
      if (!mounted) return;
      setState(() => _remindDays = saved);
      s.notifyChanged();
      try {
        await s.reminders.scheduleUpcoming();
      } catch (_) {}
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已保存：${saved == 0 ? '扣费当天提醒' : '提前 $saved 天提醒'}')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _renew(SubscriptionView v) async {
    final s = _s!;
    final anchor = v.nextBillingAt != null ? DateTime.fromMillisecondsSinceEpoch(v.nextBillingAt!) : s.clock.now();
    final next = nextBilling(anchor, v.billingCycle);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('确认续费')),
        content: Text('确认后会生成一条新的支出流水（${Money.cents(v.amountCents).format(symbol: true)}），并把下次扣费日推进到 ${localDate(next)}。\n\n到期仅提醒，不会自动扣账。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('确认续费'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.subscriptions.renew(v.transactionId);
      s.notifyChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已生成续费支出，下次扣费日 ${localDate(next)}')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _cancel(SubscriptionView v) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('取消订阅？')),
        content: Text(AppStrings.of(context).tr('取消后不再提醒续费，历史支出流水保留。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('保留'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('确认取消')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.subscriptions.cancel(v.transactionId);
    s.notifyChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/subscriptions/new'),
        tooltip: AppStrings.of(context).tr('新增订阅'),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('订阅'),
              subtitle: '到期仅提醒，绝不自动记账 · 提前 $_remindDays 天',
              actions: [
                TextButton(onPressed: _editRemindDays, child: Text(AppStrings.of(context).tr('提醒设置'), style: const TextStyle(fontSize: 12))),
              ],
            ),
            Expanded(
              child: StreamBuilder<List<SubscriptionView>>(
                stream: s.subscriptions.watchAll(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有订阅'),
                      hint: AppStrings.of(context).tr('登记订阅后，到期当天会提醒你确认续费（不会自动生成账目）'),
                      icon: Icons.autorenew,
                      action: FilledButton(
                        onPressed: () => context.push('/subscriptions/new'),
                        child: Text(AppStrings.of(context).tr('新增订阅')),
                      ),
                    );
                  }
                  final stats = SubscriptionRepository.computeStats(list, now: s.clock.now());
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                    children: [
                      _statsCard(t, stats),
                      const SizedBox(height: 12),
                      for (final v in list) ...[
                        _subscriptionCard(context, t, v),
                        const SizedBox(height: 12),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statsCard(PaperTheme t, SubscriptionStats stats) {
    final next = stats.nextDue;
    final dueText = next == null
        ? null
        : '下次扣费：${next.name} · ${localDate(DateTime.fromMillisecondsSinceEpoch(next.nextBillingAt!))}（${stats.nextDueDays == 0 ? '今天' : stats.nextDueDays < 0 ? '已过期' : '${stats.nextDueDays} 天后'}）';
    final cycles = [
      for (final c in SubscriptionRepository.cycles)
        if ((stats.cycleCounts[c] ?? 0) > 0) '${cycleLabel(c)} ${stats.cycleCounts[c]}',
    ];
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppStrings.of(context).tr('订阅概览'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _statItem(t, AppStrings.of(context).tr('活跃订阅'), '${stats.activeCount} 项')),
              Expanded(child: _statItem(t, AppStrings.of(context).tr('月均成本'), Money.cents(stats.monthlyCents).format(symbol: true))),
              Expanded(child: _statItem(t, AppStrings.of(context).tr('年化成本'), Money.cents(stats.yearlyCents).format(symbol: true))),
            ],
          ),
          if (dueText != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(dueText, style: TextStyle(fontSize: 12, color: t.colors.hint)),
            ),
          if (cycles.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('周期分布：${cycles.join(' · ')}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
            ),
        ],
      ),
    );
  }

  Widget _statItem(PaperTheme t, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: t.colors.hint)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
        ],
      );

  Widget _subscriptionCard(BuildContext context, PaperTheme t, SubscriptionView v) {
    final next = v.nextBillingAt != null ? DateTime.fromMillisecondsSinceEpoch(v.nextBillingAt!) : null;
    final active = v.status == 'active';
                          return PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colors.text)),
                                    ),
                                    if (!active) PaperBadge(label: AppStrings.of(context).tr('已取消')),
                                    if (active && v.autoRenew) PaperBadge(label: AppStrings.of(context).tr('自动续费标记'), kind: BadgeKind.accent),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text('${cycleLabel(v.billingCycle)} · ${Money.cents(v.amountCents).format(symbol: true)}', style: TextStyle(fontSize: 13, color: t.colors.text2)),
                                const SizedBox(height: 2),
                                Text(
                                  next == null ? '下次扣费日未设置' : '下次扣费日 ${localDate(next)} · 仅提醒不自动记账',
                                  style: TextStyle(fontSize: 12, color: t.colors.hint),
                                ),
                        if (active)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text('折合年化 ${Money.cents(SubscriptionRepository.yearlyCentsFor(v.billingCycle, v.amountCents)).format(symbol: true)}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                          ),
                                if (v.remindSentAt != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text('已提醒：${localDate(DateTime.fromMillisecondsSinceEpoch(v.remindSentAt!))}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                  ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    TextButton(
                                      onPressed: () => context.push('/ledger/${v.transactionId}'),
                                      child: Text(AppStrings.of(context).tr('查看流水'), style: const TextStyle(fontSize: 12)),
                                    ),
                                    const Spacer(),
                                    if (active) ...[
                                      TextButton(
                                        onPressed: () => _cancel(v),
                                        style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                        child: Text(AppStrings.of(context).tr('取消订阅'), style: const TextStyle(fontSize: 12)),
                                      ),
                                      FilledButton(
                                        onPressed: () => _renew(v),
                                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
                                        child: Text(AppStrings.of(context).tr('确认续费'), style: const TextStyle(fontSize: 12)),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
  }
}
