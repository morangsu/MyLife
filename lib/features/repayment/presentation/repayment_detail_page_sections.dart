part of 'repayment_detail_page.dart';

/// 回本详情页：主体 UI 构建段（从页面拆出）。
extension RepaymentDetailPageSections on _RepaymentDetailPageState {
  Widget buildImpl(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: FutureBuilder<_DetailData?>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData && snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snap.data;
            if (data == null) {
              return Column(
                children: [
                  PageHeader(title: AppStrings.of(context).tr('回本详情'), showBack: true),
                  Expanded(
                    child: EmptyState(
                      title: AppStrings.of(context).tr('回本项不存在'),
                      icon: Icons.autorenew,
                      action: FilledButton(onPressed: () => context.pop(), child: Text(AppStrings.of(context).tr('返回'))),
                    ),
                  ),
                ],
              );
            }
            final v = data.view;
            final now = s.clock.now();
            final p = v.progress(now);
            final modeLabel = v.mode == 'by_uses' ? AppStrings.of(context).tr('按次数') : AppStrings.of(context).tr('按时间');
            final title = v.note != null && v.note!.isNotEmpty ? v.note! : AppStrings.of(context).tr('回本项');
            final alloc = Allocation(totalCents: v.amountCents, periods: p.periods);
            final showSchedule = p.periods <= 24;
            return Column(
              children: [
                PageHeader(
                  title: AppStrings.of(context).tr('回本详情'),
                  subtitle: title,
                  showBack: true,
                  actions: [
                    IconButton(
                      onPressed: () => context.push('/ledger/${v.transactionId}'),
                      icon: const Icon(Icons.receipt_long_outlined),
                      tooltip: AppStrings.of(context).tr('查看关联账目'),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          children: [
                            Wrap(
                              spacing: 6,
                              children: [
                                PaperBadge(label: modeLabel, kind: BadgeKind.accent),
                                _StatusBadge(status: v.status),
                              ],
                            ),
                            const SizedBox(height: 10),
                            MoneyText(Money.cents(v.amountCents).format(), size: 34),
                            const SizedBox(height: 4),
                            Text('开始于 ${v.startDate}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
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
                                Expanded(child: StatBlock(value: Money.cents(p.cumulativeCents).format(), label: '已回本 S(${p.completedUnits})', color: t.colors.accentStrong)),
                                Expanded(child: StatBlock(value: Money.cents(p.remainingCents).format(), label: '剩余')),
                              ],
                            ),
                            const SizedBox(height: 12),
                            PaperProgress(value: p.ratio),
                            const SizedBox(height: 6),
                            Text(
                              v.mode == 'by_uses' ? '进度 ${p.completedUnits} / ${p.periods} 次（百分比用 u/N，不参与金额计算）' : '进度 ${p.completedUnits} / ${p.periods} 月',
                              style: TextStyle(fontSize: 12, color: t.colors.hint),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppStrings.of(context).tr('每期计划（余数分配）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            const SizedBox(height: 10),
                            if (showSchedule)
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (var i = 1; i <= p.periods; i++)
                                    PaperPill(label: '第$i期 ${Money.cents(alloc.installment(i)).format()}'),
                                ],
                              )
                            else
                              Text('共 ${p.periods} 期，前 ${alloc.r} 期各 ${Money.cents(alloc.q + 1).format()}，其余各 ${Money.cents(alloc.q).format()}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppStrings.of(context).tr('使用日志'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            const SizedBox(height: 8),
                            if (data.logs.isEmpty)
                              Text(AppStrings.of(context).tr('暂无打卡记录'), style: TextStyle(fontSize: 12, color: t.colors.hint))
                            else
                              for (final log in data.logs)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${localDate(DateTime.fromMillisecondsSinceEpoch(log.usedAt))} ${DateTime.fromMillisecondsSinceEpoch(log.usedAt).hour.toString().padLeft(2, '0')}:${DateTime.fromMillisecondsSinceEpoch(log.usedAt).minute.toString().padLeft(2, '0')}',
                                          style: TextStyle(fontSize: 13, color: t.colors.text2),
                                        ),
                                      ),
                                      if (log.note != null && log.note!.isNotEmpty)
                                        Text(log.note!, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (v.status == 'active') ...[
                        Row(
                          children: [
                            if (v.mode == 'by_uses')
                              Expanded(
                                child: FilledButton(onPressed: _checkIn, child: Text(AppStrings.of(context).tr('打卡'))),
                              ),
                            if (v.mode == 'by_uses') const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(onPressed: () => _editAmount(v), child: Text(AppStrings.of(context).tr('编辑金额'))),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _cancel,
                                style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                                child: Text(AppStrings.of(context).tr('取消回本')),
                              ),
                            ),
                          ],
                        ),
                      ] else if (v.status == 'done') ...[
                        OutlinedButton(onPressed: () => _editAmount(v), child: Text(AppStrings.of(context).tr('编辑金额'))),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
