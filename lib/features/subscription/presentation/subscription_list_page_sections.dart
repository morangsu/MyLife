part of 'subscription_list_page.dart';

/// 订阅列表页：主体列表与订阅卡片 UI 构建段（从页面拆出）。
extension SubscriptionListPageSections on _SubscriptionListPageState {
  Widget buildImpl(BuildContext context) {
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
  Widget statsCardImpl(PaperTheme t, SubscriptionStats stats) {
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
  Widget statItemImpl(PaperTheme t, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: t.colors.hint)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
        ],
      );
  Widget subscriptionCardImpl(BuildContext context, PaperTheme t, SubscriptionView v) {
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
