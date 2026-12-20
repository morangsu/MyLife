part of 'bill_detail_page.dart';

/// 账单详情页：账单加载、编辑、还款与删除等状态动作（从页面拆出）。
extension BillDetailPageActions on _BillDetailPageState {
  Future<_BillData?> loadImpl(AppServices s) async {
    final bill = await s.credit.getBill(widget.billId);
    if (bill == null) return null;
    final card = await s.credit.getCard(bill.cardId);
    final paid = await s.credit.paidTotal(widget.billId);
    final txns = await (s.db.select(s.db.transactions)
          ..where((t) => t.deletedAt.isNull() & t.creditCardBillId.equals(widget.billId) & t.kind.equals('transfer'))
          ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
        .get();
    return _BillData(bill: bill, card: card, paidCents: paid, txns: txns);
  }
  Future<void> editImpl(_BillData data) async {
    final s = _s!;
    final bill = data.bill;
    final amountCtrl = TextEditingController(text: bill.statementAmountCents != null ? Money.cents(bill.statementAmountCents!).format() : '');
    final minCtrl = TextEditingController(text: bill.minPaymentCents != null ? Money.cents(bill.minPaymentCents!).format() : '');
    final dueCtrl = TextEditingController(text: bill.dueDate);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('编辑账单')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: amountCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppStrings.of(context).tr('应还额（可留空）'), prefixText: '¥ ')),
              const SizedBox(height: 10),
              TextField(controller: minCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppStrings.of(context).tr('最低还款（可留空）'), prefixText: '¥ ')),
              const SizedBox(height: 10),
              TextField(controller: dueCtrl, decoration: InputDecoration(labelText: AppStrings.of(context).tr('到期日 YYYY-MM-DD'))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('保存'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final amount = amountCtrl.text.trim().isEmpty ? null : Money.parse(amountCtrl.text).cents;
      final min = minCtrl.text.trim().isEmpty ? null : Money.parse(minCtrl.text).cents;
      final due = dueCtrl.text.trim();
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(due)) throw FormatException(AppStrings.of(context).tr('到期日格式应为 YYYY-MM-DD'));
      await s.credit.updateBill(
        id: bill.id,
        amountCents: amount,
        clearAmount: amount == null,
        minPaymentCents: min,
        clearMin: min == null,
        dueDate: due,
      );
      s.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
  Future<void> payImpl(_BillData data) async {
    final s = _s!;
    final bill = data.bill;
    final remaining = bill.statementAmountCents != null ? bill.statementAmountCents! - data.paidCents : 0;
    final ctrl = TextEditingController(text: remaining > 0 ? Money.cents(remaining).format() : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('确认还款')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppStrings.of(context).tr('还款记为转账，不计入支出统计与预算；部分还款可多次，累计达到应还额自动标记已还。'), style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(controller: ctrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppStrings.of(context).tr('还款金额'), prefixText: '¥ ')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('确认还款'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final money = Money.parse(ctrl.text);
      await s.credit.payBill(billId: bill.id, amountCents: money.cents, occurredAt: s.clock.now());
      s.notifyChanged();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('还款已记录（转账，不计收支）'))));
    } catch (e) {
      final msg = e is FormatException ? '${AppStrings.of(context).tr('还款金额无效：')}${e.message}' : '$e';
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }
  Future<void> deleteImpl(_BillData data) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除账单？')),
        content: Text(AppStrings.of(context).tr('账单进入回收站；已有还款流水不会删除。')),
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
    await s.credit.softDeleteBill(widget.billId);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }
}
