part of 'ledger_page.dart';

/// 记账主页：流水列表与单条流水行构建段（从页面拆出）。
extension LedgerPageTransactionList on _LedgerPageState {
  Widget buildTransactionListSectionImpl(BuildContext context, PaperTheme t, AppServices s, String month) {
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
