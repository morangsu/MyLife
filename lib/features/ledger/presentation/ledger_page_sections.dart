part of 'ledger_page.dart';

/// 记账主页：总览卡片与流水列表构建段（从页面拆出）。
extension LedgerPageSections on _LedgerPageState {
  Widget buildOverviewSectionImpl(BuildContext context, PaperTheme t, AppServices s, String month) {
    Widget miniStat({
      required IconData icon,
      required String label,
      required String value,
      required String sub,
      required Color color,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 13, color: t.colors.text3),
                    const SizedBox(width: 4),
                    Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: t.colors.text3)),
                  ],
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
                ),
                const SizedBox(height: 1),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: t.colors.hint)),
              ],
            ),
          ),
        ),
      );
    }
    return FutureBuilder<_LedgerOverview>(
      future: _overviewFor(month),
      builder: (context, snap) {
        final o = snap.data;
        final sum = o?.summary;
        final budget = o?.budget;
        final budgetTotal = budget == null ? null : (budget.totalBudgetCents ?? (budget.categoryBudgetTotalCents > 0 ? budget.categoryBudgetTotalCents : null));
        final spent = budget?.spentCents ?? 0;
        final budgetColor = budgetTotal != null && budgetTotal > 0 && spent > budgetTotal
            ? t.colors.danger
            : (budgetTotal != null && budgetTotal > 0 && spent * 100 >= budgetTotal * 80 ? t.colors.warning : t.colors.accentStrong);
        final budgetValue = budgetTotal != null ? Money.cents(budgetTotal).format(symbol: true, thousands: true) : AppStrings.of(context).tr('未设预算');
        final budgetSub = budgetTotal != null ? '${AppStrings.of(context).tr('已用')} ${Money.cents(spent).format(symbol: true, thousands: true)}' : AppStrings.of(context).tr('点击去设置');
        final subValue = '${Money.cents(o?.subscriptionMonthlyCents ?? 0).format(symbol: true, thousands: true)}/${AppStrings.of(context).tr('月')}';
        final subSub = '${o?.subscriptionCount ?? 0} ${AppStrings.of(context).tr('个活跃')}';
        final insValue = Money.cents(o?.insuranceCents ?? 0).format(symbol: true, thousands: true);
        final insSub = '${AppStrings.of(context).tr('本月')} ${o?.insuranceCount ?? 0} ${AppStrings.of(context).tr('笔')}';
        return PaperCard(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(Icons.chevron_left),
                    tooltip: AppStrings.of(context).tr('上个月'),
                    visualDensity: VisualDensity.compact,
                  ),
                  Expanded(
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.calendar_month_outlined, size: 15, color: t.colors.accentStrong),
                          const SizedBox(width: 6),
                          Text('${_month!.year}${AppStrings.of(context).tr('年')}${_month!.month}${AppStrings.of(context).tr('月')}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.colors.text)),
                          if (month == monthKey(s.clock.now())) ...[
                            const SizedBox(width: 6),
                            PaperBadge(label: AppStrings.of(context).tr('本月'), kind: BadgeKind.accent),
                          ],
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(Icons.chevron_right),
                    tooltip: AppStrings.of(context).tr('下个月'),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 12, 6, 2),
                child: Row(
                  children: [
                    Expanded(child: StatBlock(value: sum == null ? '—' : Money.cents(sum.incomeCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('收入'), color: t.colors.success)),
                    Expanded(child: StatBlock(value: sum == null ? '—' : Money.cents(sum.expenseCents).format(symbol: true, thousands: true), label: '支出')),
                    Expanded(child: StatBlock(value: sum == null ? '—' : Money.cents(sum.balanceCents < 0 ? 0 : sum.balanceCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('结余'), color: t.colors.accentStrong)),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    miniStat(icon: Icons.savings_outlined, label: AppStrings.of(context).tr('预算'), value: budgetValue, sub: budgetSub, color: budgetColor, onTap: () => context.push('/budgets')),
                    Container(width: 1, height: 42, color: t.colors.border),
                    miniStat(icon: Icons.subscriptions_outlined, label: AppStrings.of(context).tr('订阅'), value: subValue, sub: subSub, color: t.colors.accentStrong, onTap: () => context.push('/subscriptions')),
                    Container(width: 1, height: 42, color: t.colors.border),
                    miniStat(icon: Icons.shield_outlined, label: AppStrings.of(context).tr('保险'), value: insValue, sub: insSub, color: t.colors.accentStrong, onTap: () => context.push('/insurance')),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget buildTransactionListImpl(BuildContext context, PaperTheme t, AppServices s, String month) =>
      LedgerPageTransactionList(this).buildTransactionListSectionImpl(context, t, s, month);
}
