part of 'transaction_detail_page.dart';

/// 交易详情页：刷新、详情加载、相似检索与删除等状态动作（从页面拆出）。
extension TransactionDetailPageActions on _TransactionDetailPageState {
  void refreshImpl() {
    if (mounted) {
      final next = _load(_s!);
      applyState(() {
        _future = next;
      });
    }
  }

  Future<_Detail?> loadImpl(AppServices s) async {
    final txn = await s.ledger.getById(widget.id);
    if (txn == null) return null;
    _sim = _loadSimilar(s, txn);
    String? catName;
    if (txn.categoryId != null) {
      final cat = await (s.db.select(s.db.categories)..where((c) => c.id.equals(txn.categoryId!))).getSingleOrNull();
      catName = cat?.name;
    }
    final refunded = txn.kind == 'expense' ? await s.ledger.refundedTotal(txn.id) : 0;
    Invoice? invoice;
    if (txn.subtype == 'invoice') {
      invoice = await (s.db.select(s.db.invoices)..where((i) => i.transactionId.equals(txn.id))).getSingleOrNull();
    }
    return _Detail(txn: txn, categoryName: catName, refundedCents: refunded, invoice: invoice);
  }

  Future<List<SemanticHit>> loadSimilarImpl(AppServices s, Transaction txn) async {
    try {
      final text = [
        if (txn.note?.isNotEmpty == true) txn.note!,
        Money.cents(txn.amountCents).format(),
        txn.localDate,
      ].join(' ');
      return await s.semantic.findSimilarText(
        text,
        entityTypes: {'transaction'},
        minScore: 0.45,
        limit: 3,
        excludeKey: 'transaction:${txn.id}',
      );
    } catch (_) {
      return const [];
    }
  }

  Future<void> deleteImpl() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除这笔账目？')),
        content: Text(AppStrings.of(context).tr('删除后进入回收站，30 天后物理删除。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('删除')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.ledger.softDeleteTransaction(widget.id);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }
}
