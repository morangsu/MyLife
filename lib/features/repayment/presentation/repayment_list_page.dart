import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/repayment_repository.dart';

/// R-01 回本列表：消费摊薄 · 不重复记账；进度条用 u/N 比例，金额由 S(k) 派生。
class RepaymentListPage extends StatefulWidget {
  const RepaymentListPage({super.key});

  @override
  State<RepaymentListPage> createState() => _RepaymentListPageState();
}

class _RepaymentListPageState extends State<RepaymentListPage> {
  String _status = 'active';

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final now = s.clock.now();
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton(
          onPressed: () => context.push('/repayment/new'),
          tooltip: AppStrings.of(context).tr('新建回本项'),
          child: const Icon(Icons.add),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('回本'), subtitle: AppStrings.of(context).tr('消费摊薄 · 不重复记账')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in [('active', AppStrings.of(context).tr('进行中')), ('done', AppStrings.of(context).tr('已完成')), ('cancelled', AppStrings.of(context).tr('已取消')), ('all', AppStrings.of(context).tr('全部'))])
                    PaperPill(
                      label: item.$2,
                      selected: _status == item.$1,
                      onTap: () => setState(() => _status = item.$1),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<List<RepayableView>>(
                stream: s.repayment.watchAll(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final all = snap.data!;
                  final list = _status == 'all' ? all : all.where((x) => x.status == _status).toList();
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有回本项'),
                      hint: AppStrings.of(context).tr('去记账时勾选“设为回本项”，或点右下新建'),
                      icon: Icons.autorenew,
                      action: FilledButton(
                        onPressed: () => context.push('/repayment/new'),
                        child: Text(AppStrings.of(context).tr('新建回本项')),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      final v = list[i];
                      final p = v.progress(now);
                      final title = v.note != null && v.note!.isNotEmpty ? v.note! : AppStrings.of(context).tr('回本项');
                      final modeLabel = v.mode == 'by_uses' ? AppStrings.of(context).tr('按次数') : AppStrings.of(context).tr('按时间');
                      final progressLabel = v.mode == 'by_uses'
                          ? '已用 ${p.completedUnits}/${p.periods} 次'
                          : '已过 ${p.completedUnits}/${p.periods} 月';
                      return PaperCard(
                        onTap: () => context.push('/repayment/${v.transactionId}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                ),
                                _StatusBadge(status: v.status),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text('$modeLabel · $progressLabel', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            const SizedBox(height: 10),
                            PaperProgress(value: p.ratio),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Text('已回本 ${Money.cents(p.cumulativeCents).format()}', style: TextStyle(fontSize: 12, color: t.colors.accentStrong, fontWeight: FontWeight.w600)),
                                const Spacer(),
                                Text('剩余 ${Money.cents(p.remainingCents).format()}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text('总额 ${Money.cents(v.amountCents).format(symbol: true)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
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
