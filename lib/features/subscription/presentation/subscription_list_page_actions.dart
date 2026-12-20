part of 'subscription_list_page.dart';

/// 订阅列表页：提醒天数设置、续费与取消等状态动作（从页面拆出）。
extension SubscriptionListPageActions on _SubscriptionListPageState {
  Future<void> loadRemindDaysImpl(AppServices s) async {
    final d = await s.appSettings.subscriptionRemindDays();
    if (mounted) applyState(() => _remindDays = d);
  }

  Future<void> editRemindDaysImpl() async {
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
      applyState(() => _remindDays = saved);
      s.notifyChanged();
      try {
        await s.reminders.scheduleUpcoming();
      } catch (_) {}
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已保存：${saved == 0 ? '扣费当天提醒' : '提前 $saved 天提醒'}')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> renewImpl(SubscriptionView v) async {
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

  Future<void> cancelImpl(SubscriptionView v) async {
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
}
