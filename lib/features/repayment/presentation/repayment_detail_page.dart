import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/repayment_repository.dart';

/// R-02 回本详情：金额 A、模式、已回本 S(k)、剩余、每期计划与使用日志；打卡/编辑金额/取消。
class RepaymentDetailPage extends StatefulWidget {
  const RepaymentDetailPage({super.key, required this.id});

  final int id;

  @override
  State<RepaymentDetailPage> createState() => _RepaymentDetailPageState();
}

class _RepaymentDetailPageState extends State<RepaymentDetailPage> {
  AppServices? _s;
  Future<_DetailData?>? _future;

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

  Future<_DetailData?> _load(AppServices s) async {
    final view = await s.repayment.getView(widget.id);
    if (view == null) return null;
    final logs = await s.repayment.usageLogs(widget.id);
    return _DetailData(view: view, logs: logs);
  }

  Future<void> _checkIn() async {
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

  Future<void> _editAmount(RepayableView view) async {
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

  Future<void> _cancel() async {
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

  @override
  Widget build(BuildContext context) {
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

class _DetailData {
  final RepayableView view;
  final List<dynamic> logs;
  const _DetailData({required this.view, required this.logs});
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'done':
        return PaperBadge(label: AppStrings.of(context).tr('已完成'), kind: BadgeKind.ok);
      case 'cancelled':
        return PaperBadge(label: AppStrings.of(context).tr('已取消'));
      default:
        return PaperBadge(label: AppStrings.of(context).tr('进行中'), kind: BadgeKind.accent);
    }
  }
}
