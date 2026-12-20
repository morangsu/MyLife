import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../../insurance/data/insurance_repository.dart';
import '../../subscription/data/subscription_repository.dart';
import '../data/ledger_repository.dart';

class _LedgerOverview {
  final LedgerSummary summary;
  final BudgetHistoryPoint? budget;
  final int subscriptionCount;
  final int subscriptionMonthlyCents;
  final int insuranceCount;
  final int insuranceCents;

  const _LedgerOverview({
    required this.summary,
    required this.budget,
    required this.subscriptionCount,
    required this.subscriptionMonthlyCents,
    required this.insuranceCount,
    required this.insuranceCents,
  });
}

/// L-01 记账主页 / 账目列表：按月的流水列表与汇总；只统计 income/expense，排除 transfer。
/// 统计卡内整合月份切换与预算/订阅/保险小项。
class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key});

  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> {
  AppServices? _s;
  DateTime? _month;
  String _filter = 'all';
  String? _overviewMonth;
  Future<_LedgerOverview>? _overviewFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _month ??= startOfMonth(s.clock.now());
    }
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _overviewMonth = null;
        _overviewFuture = null;
      });
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  void _shiftMonth(int delta) {
    setState(() {
      final m = _month!;
      _month = DateTime(m.year, m.month + delta);
    });
  }

  Future<_LedgerOverview> _overviewFor(String month) {
    if (_overviewMonth == month && _overviewFuture != null) return _overviewFuture!;
    _overviewMonth = month;
    final f = _loadOverview(month);
    _overviewFuture = f;
    return f;
  }

  Future<_LedgerOverview> _loadOverview(String month) async {
    final s = _s!;
    final summary = await s.ledger.summaryForMonth(month);
    final hist = await s.ledger.budgetHistory(month, months: 1);
    final budget = hist.isEmpty ? null : hist.first;
    final subs = await s.subscriptions.watchAll().first;
    final subStats = SubscriptionRepository.computeStats(subs, now: s.clock.now());
    final ins = await InsuranceRepository(db: s.db, clock: s.clock, ledger: s.ledger).watchAll().first;
    final monthIns = ins.where((v) => v.localDate.startsWith('$month-')).toList();
    final insCents = monthIns.fold<int>(0, (a, v) => a + v.amountCents);
    return _LedgerOverview(
      summary: summary,
      budget: budget,
      subscriptionCount: subStats.activeCount,
      subscriptionMonthlyCents: subStats.monthlyCents,
      insuranceCount: monthIns.length,
      insuranceCents: insCents,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final month = monthKey(_month!);
    Widget miniStat({
      required IconData icon,
      required String label,
      required String value,
      required String sub,
      required Color color,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 13, color: t.colors.text3),
                    const SizedBox(width: 4),
                    Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: t.colors.text3)),
                  ],
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
                ),
                const SizedBox(height: 1),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: t.colors.hint)),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: t.colors.bg,
      // 外壳 extendBody + 悬浮玻璃底栏：FAB 上移避免被底栏遮挡
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton(
          onPressed: () => context.push('/ledger/new'),
          tooltip: AppStrings.of(context).tr('记一笔'),
          child: const Icon(Icons.add),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('记账'),
              subtitle: AppStrings.of(context).tr('月度流水与固定支出'),
              actions: [
                IconButton(
                  onPressed: () => context.push('/search'),
                  icon: const Icon(Icons.search),
                  tooltip: AppStrings.of(context).tr('搜索'),
                ),
                IconButton(
                  onPressed: () => context.push('/reports'),
                  icon: const Icon(Icons.bar_chart),
                  tooltip: AppStrings.of(context).tr('报表'),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                children: [
                  FutureBuilder<_LedgerOverview>(
                    future: _overviewFor(month),
                    builder: (context, snap) {
                      final o = snap.data;
                      final sum = o?.summary;
                      final budget = o?.budget;
                      final budgetTotal = budget == null ? null : (budget.totalBudgetCents ?? (budget.categoryBudgetTotalCents > 0 ? budget.categoryBudgetTotalCents : null));
                      final spent = budget?.spentCents ?? 0;
                      final budgetColor = budgetTotal != null && budgetTotal > 0 && spent > budgetTotal
                          ? t.colors.danger
                          : (budgetTotal != null && budgetTotal > 0 && spent * 100 >= budgetTotal * 80 ? t.colors.warning : t.colors.accentStrong);
                      final budgetValue = budgetTotal != null ? Money.cents(budgetTotal).format(symbol: true, thousands: true) : AppStrings.of(context).tr('未设预算');
                      final budgetSub = budgetTotal != null ? '${AppStrings.of(context).tr('已用')} ${Money.cents(spent).format(symbol: true, thousands: true)}' : AppStrings.of(context).tr('点击去设置');
                      final subValue = '${Money.cents(o?.subscriptionMonthlyCents ?? 0).format(symbol: true, thousands: true)}/${AppStrings.of(context).tr('月')}';
                      final subSub = '${o?.subscriptionCount ?? 0} ${AppStrings.of(context).tr('个活跃')}';
                      final insValue = Money.cents(o?.insuranceCents ?? 0).format(symbol: true, thousands: true);
                      final insSub = '${AppStrings.of(context).tr('本月')} ${o?.insuranceCount ?? 0} ${AppStrings.of(context).tr('笔')}';
                      return PaperCard(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  onPressed: () => _shiftMonth(-1),
                                  icon: const Icon(Icons.chevron_left),
                                  tooltip: AppStrings.of(context).tr('上个月'),
                                  visualDensity: VisualDensity.compact,
                                ),
                                Expanded(
                                  child: Center(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.calendar_month_outlined, size: 15, color: t.colors.accentStrong),
                                        const SizedBox(width: 6),
                                        Text('${_month!.year}${AppStrings.of(context).tr('年')}${_month!.month}${AppStrings.of(context).tr('月')}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.colors.text)),
                                        if (month == monthKey(s.clock.now())) ...[
                                          const SizedBox(width: 6),
                                          PaperBadge(label: AppStrings.of(context).tr('本月'), kind: BadgeKind.accent),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => _shiftMonth(1),
                                  icon: const Icon(Icons.chevron_right),
                                  tooltip: AppStrings.of(context).tr('下个月'),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            const Divider(height: 1),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(6, 12, 6, 2),
                              child: Row(
                                children: [
                                  Expanded(child: StatBlock(value: sum == null ? '—' : Money.cents(sum.incomeCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('收入'), color: t.colors.success)),
                                  Expanded(child: StatBlock(value: sum == null ? '—' : Money.cents(sum.expenseCents).format(symbol: true, thousands: true), label: '支出')),
                                  Expanded(child: StatBlock(value: sum == null ? '—' : Money.cents(sum.balanceCents < 0 ? 0 : sum.balanceCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('结余'), color: t.colors.accentStrong)),
                                ],
                              ),
                            ),
                            const Divider(height: 1),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  miniStat(icon: Icons.savings_outlined, label: AppStrings.of(context).tr('预算'), value: budgetValue, sub: budgetSub, color: budgetColor, onTap: () => context.push('/budgets')),
                                  Container(width: 1, height: 42, color: t.colors.border),
                                  miniStat(icon: Icons.subscriptions_outlined, label: AppStrings.of(context).tr('订阅'), value: subValue, sub: subSub, color: t.colors.accentStrong, onTap: () => context.push('/subscriptions')),
                                  Container(width: 1, height: 42, color: t.colors.border),
                                  miniStat(icon: Icons.shield_outlined, label: AppStrings.of(context).tr('保险'), value: insValue, sub: insSub, color: t.colors.accentStrong, onTap: () => context.push('/insurance')),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PaperPill(label: AppStrings.of(context).tr('全部'), selected: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
                      PaperPill(label: AppStrings.of(context).tr('支出'), selected: _filter == 'expense', onTap: () => setState(() => _filter = 'expense')),
                      PaperPill(label: AppStrings.of(context).tr('收入'), selected: _filter == 'income', onTap: () => setState(() => _filter = 'income')),
                      PaperPill(label: AppStrings.of(context).tr('转账'), selected: _filter == 'transfer', onTap: () => setState(() => _filter = 'transfer')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // 预算/订阅/保险已并入上方统计卡（金额+入口）；此处只留记账工具入口
                      PaperPill(label: AppStrings.of(context).tr('分类'), icon: Icons.category_outlined, onTap: () => context.push('/categories')),
                      PaperPill(label: AppStrings.of(context).tr('报表'), icon: Icons.bar_chart, onTap: () => context.push('/reports')),
                      PaperPill(label: AppStrings.of(context).tr('信用卡'), icon: Icons.credit_card, onTap: () => context.push('/credit')),
                      PaperPill(label: AppStrings.of(context).tr('发票'), icon: Icons.receipt_long_outlined, onTap: () => context.push('/invoices')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  StreamBuilder<List<Category>>(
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
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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
