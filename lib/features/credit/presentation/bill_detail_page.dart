import 'package:drift/drift.dart' hide Column;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// C-04 / C-05 账单详情：应还额/最低还款可空且拒 0/负（RFC-027）；NULL 不参与 paid 判定；
/// 确认还款才生成 transfer 流水（不计收支/预算）。
class BillDetailPage extends StatefulWidget {
  const BillDetailPage({super.key, required this.billId});

  final int billId;

  @override
  State<BillDetailPage> createState() => _BillDetailPageState();
}

class _BillDetailPageState extends State<BillDetailPage> {
  AppServices? _s;
  Future<_BillData?>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = _load(s);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _load(_s!);
      setState(() {
        _future = next;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<_BillData?> _load(AppServices s) async {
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

  Future<void> _edit(_BillData data) async {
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

  Future<void> _pay(_BillData data) async {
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

  Future<void> _delete(_BillData data) async {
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

  @override
  Widget build(BuildContext context) {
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

  Widget _kv(PaperTheme t, String k, String v, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Text(k, style: TextStyle(fontSize: 13, color: t.colors.hint)),
          const Spacer(),
          Text(v, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: highlight ? t.colors.accentStrong : t.colors.text)),
        ],
      ),
    );
  }
}

class _BillData {
  final CreditCardBill bill;
  final CreditCard? card;
  final int paidCents;
  final List<Transaction> txns;

  const _BillData({required this.bill, required this.card, required this.paidCents, required this.txns});
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'paid':
        return PaperBadge(label: AppStrings.of(context).tr('已还'), kind: BadgeKind.ok);
      case 'partial':
        return PaperBadge(label: AppStrings.of(context).tr('部分还款'), kind: BadgeKind.warn);
      case 'overdue':
        return PaperBadge(label: AppStrings.of(context).tr('已逾期'), kind: BadgeKind.danger);
      default:
        return PaperBadge(label: AppStrings.of(context).tr('待还'), kind: BadgeKind.accent);
    }
  }
}
