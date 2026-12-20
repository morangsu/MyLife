part of 'repayment_detail_page.dart';

/// 回本详情页：加载、打卡、编辑金额与取消等状态动作（从页面拆出）。
extension RepaymentDetailPageActions on _RepaymentDetailPageState {
  Future<_DetailData?> loadImpl(AppServices s) async {
    final view = await s.repayment.getView(widget.id);
    if (view == null) return null;
    final logs = await s.repayment.usageLogs(widget.id);
    return _DetailData(view: view, logs: logs);
  }
  Future<void> checkInImpl() async {
    final s = _s!;
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('记录一次使用')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: noteCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('备注（可空）'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('打卡'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.repayment.checkIn(widget.id, note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim());
      s.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
  Future<void> editAmountImpl(RepayableView view) async {
    final s = _s!;
    final ctrl = TextEditingController(text: Money.cents(view.amountCents).format());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('编辑回本金额')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppStrings.of(context).tr('修改将按新金额重算回本进度、剩余与状态，并写入审计。'), style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(controller: ctrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppStrings.of(context).tr('新金额'), prefixText: '¥ ')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('确认修改'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final money = Money.parse(ctrl.text);
      await s.repayment.updateAmount(widget.id, money.cents);
      s.notifyChanged();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('金额已改，回本进度已按新金额重算'))));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
  Future<void> cancelImpl() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('取消回本项？')),
        content: Text(AppStrings.of(context).tr('取消后摊薄进度冻结，使用日志保留，可随时回看。此操作不会删除关联账目。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('再想想'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('确认取消')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.repayment.cancel(widget.id);
    s.notifyChanged();
  }
}
