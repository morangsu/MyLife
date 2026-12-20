part of 'transaction_detail_page.dart';

/// 交易详情页：主体 UI 构建段（从页面拆出）。
extension TransactionDetailPageSections on _TransactionDetailPageState {
  Widget buildImpl(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: FutureBuilder<_Detail?>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done && !snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = snap.data;
            if (data == null) {
              return Column(
                children: [
                  PageHeader(title: AppStrings.of(context).tr('账目详情'), showBack: true),
                  Expanded(
                    child: EmptyState(
                      title: AppStrings.of(context).tr('账目不存在'),
                      icon: Icons.receipt_long_outlined,
                      action: FilledButton(onPressed: () => context.pop(), child: Text(AppStrings.of(context).tr('返回'))),
                    ),
                  ),
                ],
              );
            }
            final txn = data.txn;
            final isTransfer = txn.kind == 'transfer';
            final money = Money.cents(txn.amountCents);
            final sign = txn.kind == 'expense' ? '-' : (txn.kind == 'income' ? '+' : '');
            final amountColor = txn.kind == 'income' ? t.colors.success : (isTransfer ? t.colors.text3 : t.colors.text);
            final time = DateTime.fromMillisecondsSinceEpoch(txn.occurredAt);
            final tags = TagService.decode(txn.tagsJson);
            return Column(
              children: [
                PageHeader(
                  title: AppStrings.of(context).tr('账目详情'),
                  showBack: true,
                  actions: [
                    IconButton(
                      onPressed: () => context.push('/ledger/${txn.id}/edit'),
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: AppStrings.of(context).tr('编辑'),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        child: Column(
                          children: [
                            Wrap(
                              spacing: 6,
                              children: [
                                PaperBadge(label: _TransactionDetailPageState._kindLabel(txn.kind), kind: isTransfer ? BadgeKind.neutral : BadgeKind.accent),
                                PaperBadge(label: _TransactionDetailPageState._sourceLabel(txn.source), kind: txn.source == 'ai' ? BadgeKind.accent : BadgeKind.neutral),
                                if (txn.aiGenerated) PaperBadge(label: AppStrings.of(context).tr('AI 生成'), kind: BadgeKind.accent),
                              ],
                            ),
                            const SizedBox(height: 10),
                            MoneyText('$sign${money.format()}', size: 34, color: amountColor),
                            const SizedBox(height: 4),
                            Text(
                              '${data.categoryName ?? (isTransfer ? AppStrings.of(context).tr('信用卡还款') : AppStrings.of(context).tr('未分类'))} · ${localDate(time)} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                              style: TextStyle(fontSize: 12, color: t.colors.hint),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          children: [
                            _kv(t, AppStrings.of(context).tr('分类'), data.categoryName ?? (isTransfer ? '—' : AppStrings.of(context).tr('未分类'))),
                            _kv(t, AppStrings.of(context).tr('标签'), tags.isEmpty ? '—' : tags.map((e) => '#$e').join(' ')),
                            _kv(t, AppStrings.of(context).tr('备注'), txn.note ?? '—'),
                            _kv(t, AppStrings.of(context).tr('来源'), AppStrings.of(context).tr(_TransactionDetailPageState._sourceLabel(txn.source))),
                            if (txn.kind == 'expense') _kv(t, AppStrings.of(context).tr('已退合计'), Money.cents(data.refundedCents).format(symbol: true)),
                            _kv(t, AppStrings.of(context).tr('记录时间'), '${localDate(DateTime.fromMillisecondsSinceEpoch(txn.createdAt))}'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (txn.subtype == 'repayable')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: OutlinedButton.icon(
                            onPressed: () => context.push('/repayment/${txn.id}'),
                            icon: const Icon(Icons.autorenew, size: 16),
                            label: Text(AppStrings.of(context).tr('查看回本进度')),
                          ),
                        ),
                      if (data.invoice != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: PaperCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(AppStrings.of(context).tr('发票信息'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const SizedBox(height: 6),
                                _kv(t, AppStrings.of(context).tr('发票号'), data.invoice!.invoiceNo ?? '—'),
                                _kv(t, AppStrings.of(context).tr('销售方'), data.invoice!.seller ?? '—'),
                                _kv(t, AppStrings.of(context).tr('图片'), data.invoice!.imagePath ?? '—'),
                              ],
                            ),
                          ),
                        ),
                      if (txn.kind != 'transfer')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: FutureBuilder<List<SemanticHit>>(
                            future: _sim,
                            builder: (context, ssnap) {
                              final hits = ssnap.data ?? const <SemanticHit>[];
                              if (hits.isEmpty) return const SizedBox.shrink();
                              return PaperCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(AppStrings.of(context).tr('相似流水推荐'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                    const SizedBox(height: 6),
                                    for (final h in hits)
                                      InkWell(
                                        onTap: () => context.push('/ledger/\${h.entityId}'),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                          child: Row(
                                            children: [
                                              Expanded(child: Text(h.chunkText.replaceAll('\n', ' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.text2))),
                                              const SizedBox(width: 8),
                                              Text('相似度 \${h.score.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      if (txn.kind == 'expense') ...[
                        FilledButton(
                          onPressed: () => context.push('/ledger/${txn.id}/refund'),
                          child: Text(AppStrings.of(context).tr('退款')),
                        ),
                        const SizedBox(height: 8),
                      ],
                      OutlinedButton(
                        onPressed: _delete,
                        style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                        child: Text(AppStrings.of(context).tr('删除（进回收站）')),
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
