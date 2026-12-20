part of 'bill_detail_page.dart';

/// 账单详情页：主体 UI 构建段（从页面拆出）。
extension BillDetailPageSections on _BillDetailPageState {
  Widget buildImpl(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: FutureBuilder<_BillData?>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done && !snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snap.data;
            if (data == null) {
              return Column(
                children: [
                  PageHeader(title: AppStrings.of(context).tr('账单详情'), showBack: true),
                  Expanded(
                    child: EmptyState(
                      title: AppStrings.of(context).tr('账单不存在'),
                      icon: Icons.receipt_long_outlined,
                      action: FilledButton(onPressed: () => context.pop(), child: Text(AppStrings.of(context).tr('返回'))),
                    ),
                  ),
                ],
              );
            }
            final bill = data.bill;
            return Column(
              children: [
                PageHeader(
                  title: AppStrings.of(context).tr('账单详情'),
                  subtitle: '${bill.statementMonth} ${AppStrings.of(context).tr('账期')}',
                  showBack: true,
                  actions: [
                    IconButton(onPressed: () => _edit(data), icon: const Icon(Icons.edit_outlined), tooltip: AppStrings.of(context).tr('编辑')),
                  ],
                ),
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
                                Expanded(child: Text('${bill.statementMonth} ${AppStrings.of(context).tr('账期')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                                _StatusBadge(status: bill.status),
                              ],
                            ),
                            const Divider(height: 20),
                            _kv(t, AppStrings.of(context).tr('应还额'), bill.statementAmountCents != null ? Money.cents(bill.statementAmountCents!).format(symbol: true) : AppStrings.of(context).tr('待填写'), highlight: bill.statementAmountCents == null),
                            _kv(t, AppStrings.of(context).tr('最低还款'), bill.minPaymentCents != null ? Money.cents(bill.minPaymentCents!).format(symbol: true) : AppStrings.of(context).tr('未填')),
                            _kv(t, AppStrings.of(context).tr('到期日'), bill.dueDate),
                            _kv(t, AppStrings.of(context).tr('累计已还'), Money.cents(data.paidCents).format(symbol: true)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppStrings.of(context).tr('还款历史'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            const SizedBox(height: 6),
                            if (data.txns.isEmpty)
                              Text(AppStrings.of(context).tr('暂无还款流水。部分还款可多次，每次一条 transfer。'), style: TextStyle(fontSize: 12, color: t.colors.hint))
                            else
                              for (final x in data.txns)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: Row(
                                    children: [
                                      Expanded(child: Text('${localDate(DateTime.fromMillisecondsSinceEpoch(x.occurredAt))} · ${AppStrings.of(context).tr('转账还款')}', style: TextStyle(fontSize: 13, color: t.colors.text2))),
                                      MoneyText(Money.cents(x.amountCents).format(), size: 13),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        color: t.colors.accentSoft,
                        child: Text(AppStrings.of(context).tr('应还额未填时可先保存占位账单；逾期将自动标记；应还额为 NULL 时不参与“已还”判定。'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: () => _pay(data), child: Text(AppStrings.of(context).tr('去还款'))),
                      const SizedBox(height: 8),
                      OutlinedButton(onPressed: () => _edit(data), child: Text(AppStrings.of(context).tr('编辑账单'))),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => _delete(data),
                        style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                        child: Text(AppStrings.of(context).tr('删除账单')),
                      ),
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
