import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/money/money.dart';
import '../../attachments/presentation/attachment_section.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/insurance_repository.dart';

/// 保险管理：保单列表（挂在 expense/subtype=insurance 流水上，1:1 附属表，不复制金额）。
class InsuranceListPage extends StatefulWidget {
  const InsuranceListPage({super.key});

  @override
  State<InsuranceListPage> createState() => _InsuranceListPageState();
}

class _InsuranceListPageState extends State<InsuranceListPage> {
  AppServices? _s;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _remove(InsuranceView v) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除这条保险记录？')),
        content: Text(AppStrings.of(context).tr('对应的保费支出流水将进入回收站（30 天内可恢复），不会物理删除。')),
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
    await s.insurances.remove(v.transactionId);
    s.notifyChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/insurance/new'),
        tooltip: AppStrings.of(context).tr('新增保险'),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('保险'), subtitle: AppStrings.of(context).tr('保费记支出 · 保单信息附属保存')),
            Expanded(
              child: StreamBuilder<List<InsuranceView>>(
                stream: s.insurances.watchAll(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有保险记录'),
                      hint: AppStrings.of(context).tr('登记保费支出与保单信息，集中查看保障期间与保额'),
                      icon: Icons.shield_outlined,
                      action: FilledButton(
                        onPressed: () => context.push('/insurance/new'),
                        child: Text(AppStrings.of(context).tr('新增保险')),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      final v = list[i];
                      final period = (v.coverageStart != null || v.coverageEnd != null)
                          ? '${v.coverageStart ?? '—'} ~ ${v.coverageEnd ?? '—'}'
                          : AppStrings.of(context).tr('未填保障期间');
                      return PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colors.text)),
                                ),
                                if (v.policyNo != null && v.policyNo!.isNotEmpty) PaperBadge(label: '${AppStrings.of(context).tr('保单 ')}${v.policyNo}'),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text('${AppStrings.of(context).tr('保费 ')}${Money.cents(v.amountCents).format(symbol: true)} · ${v.localDate}', style: TextStyle(fontSize: 13, color: t.colors.text2)),
                            const SizedBox(height: 2),
                            Text(
                              v.coverageAmountCents != null ? '${AppStrings.of(context).tr('保额 ')}${Money.cents(v.coverageAmountCents!).format(symbol: true, thousands: true)}' : AppStrings.of(context).tr('保额未填'),
                              style: TextStyle(fontSize: 12, color: t.colors.hint),
                            ),
                            Text('${AppStrings.of(context).tr('保障期间：')}$period', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            if (v.note != null && v.note!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(v.note!, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              ),
                            const SizedBox(height: 4),
                            AttachmentSection(ownerType: 'insurance', ownerId: v.transactionId),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                TextButton(
                                  onPressed: () => context.push('/ledger/${v.transactionId}'),
                                  child: Text(AppStrings.of(context).tr('查看流水'), style: const TextStyle(fontSize: 12)),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => _remove(v),
                                  style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                  child: Text(AppStrings.of(context).tr('删除'), style: const TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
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
