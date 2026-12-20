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

  Widget buildTransactionListImpl(BuildContext context, PaperTheme t, AppServices s, String month) {
    return StreamBuilder<List<Category>>(
      stream: s.ledger.watchCategories(includeArchived: true),
      builder: (context, catSnap) {
        final catName = {for (final c in (catSnap.data ?? <Category>[])) c.id: c.name};
        return StreamBuilder<List<Transaction>>(
          stream: s.ledger.watchMonth(month),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final all = snap.data!;
            final list = _filter == 'all' ? all : all.where((x) => x.kind == _filter).toList();
            if (list.isEmpty) {
              return EmptyState(
                title: AppStrings.of(context).tr('本月还没有记录'),
                hint: AppStrings.of(context).tr('点击右下角按钮记一笔'),
                icon: Icons.account_balance_wallet_outlined,
                action: FilledButton(
                  onPressed: () => context.push('/ledger/new'),
                  child: const Text('记一笔'),
                ),
              );
            }
            final grouped = <String, List<Transaction>>{};
            for (final x in list) {
              grouped.putIfAbsent(x.localDate, () => []).add(x);
            }
            final dates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final date in dates) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
                    child: Text(date, style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
                  ),
                  PaperCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(
                      children: [
                        for (final x in grouped[date]!)
                          _TxnRow(
                            txn: x,
                            categoryName: x.categoryId != null ? catName[x.categoryId] : null,
                            onTap: () => context.push('/ledger/${x.id}'),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

class _TxnRow extends StatelessWidget {
  const _TxnRow({required this.txn, required this.categoryName, required this.onTap});

  final Transaction txn;
  final String? categoryName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final isTransfer = txn.kind == 'transfer';
    final money = Money.cents(txn.amountCents);
    final String amountText = txn.kind == 'expense'
        ? '-${money.format()}'
        : (txn.kind == 'income' ? '+${money.format()}' : money.format());
    final Color amountColor = txn.kind == 'income' ? t.colors.success : (isTransfer ? t.colors.text3 : t.colors.text);
    final time = DateTime.fromMillisecondsSinceEpoch(txn.occurredAt);
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    final title = txn.subtype == 'credit_card_repayment'
        ? '信用卡还款'
        : (txn.note != null && txn.note!.isNotEmpty ? txn.note! : (categoryName ?? '未分类'));
    final subParts = <String>[
      '$hh:$mm',
      _sourceLabel(txn.source),
      if (isTransfer) '不计收支',
    ];
    final tags = TagService.decode(txn.tagsJson);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: t.colors.surface2, borderRadius: BorderRadius.circular(12)),
              child: Icon(isTransfer ? Icons.credit_card : Icons.account_balance_wallet_outlined, size: 18, color: t.colors.text2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text),
                        ),
                      ),
                      if (txn.aiGenerated) ...[
                        const SizedBox(width: 6),
                        const PaperBadge(label: 'AI', kind: BadgeKind.accent),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(subParts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                  if (tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final tag in tags)
                            Text('#$tag', style: TextStyle(fontSize: 11, color: t.colors.accentStrong)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            MoneyText(amountText, size: 14, color: amountColor),
          ],
        ),
      ),
    );
  }

  static String _sourceLabel(String source) {
    switch (source) {
      case 'ocr':
        return '拍照';
      case 'ai':
        return 'AI';
      case 'import':
        return '导入';
      default:
        return '手动';
    }
  }
}
