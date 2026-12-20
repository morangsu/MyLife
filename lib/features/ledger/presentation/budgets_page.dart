import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ledger_repository.dart';

/// L-06 预算列表与设置：月度/分类预算；接近阈值（80%）与超支各只提醒一次（budget_alerts 去抖，RFC-017）。
class BudgetsPage extends StatefulWidget {
  const BudgetsPage({super.key});

  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends State<BudgetsPage> {
  AppServices? _s;
  DateTime? _month;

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
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _editBudget({Budget? existing, required List<Category> categories}) async {
    final s = _s!;
    final month = monthKey(_month!);
    int categoryId = existing?.categoryId ?? 0;
    final limitCtrl = TextEditingController(text: existing != null ? Money.cents(existing.limitCents).format() : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final t = PaperTheme.of(ctx);
          return AlertDialog(
            title: Text(existing == null ? AppStrings.of(context).tr('新增预算') : AppStrings.of(context).tr('编辑预算')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${AppStrings.of(context).tr('月份')}：$month', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                  const SizedBox(height: 10),
                  Text(AppStrings.of(context).tr('分类（总预算留空）'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      PaperPill(label: AppStrings.of(context).tr('总预算'), selected: categoryId == 0, onTap: () => setLocal(() => categoryId = 0)),
                      for (final c in categories)
                        PaperPill(label: c.name, selected: categoryId == c.id, onTap: () => setLocal(() => categoryId = c.id)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: limitCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: AppStrings.of(context).tr('上限'), prefixText: '¥ '),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('保存'))),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    try {
      final money = Money.parse(limitCtrl.text);
      await s.ledger.upsertBudget(month: month, categoryId: categoryId, limitCents: money.cents);
      s.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final month = monthKey(_month!);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: StreamBuilder<List<Category>>(
          stream: s.ledger.watchCategories(),
          builder: (context, catSnap) {
            final categories = catSnap.data ?? const <Category>[];
            final catName = {for (final c in categories) c.id: c.name};
            return Column(
              children: [
                PageHeader(
                  title: AppStrings.of(context).tr('预算'),
                  subtitle: '$month${month == monthKey(s.clock.now()) ? AppStrings.of(context).tr('（本月）') : ''}',
                  showBack: true,
                  actions: [
                    if (month != monthKey(s.clock.now()))
                      TextButton(
                        onPressed: () => setState(() => _month = startOfMonth(s.clock.now())),
                        child: Text(AppStrings.of(context).tr('本月'), style: const TextStyle(fontSize: 12)),
                      ),
                    IconButton(
                      onPressed: () => _shiftMonth(-1),
                      icon: const Icon(Icons.chevron_left),
                      tooltip: AppStrings.of(context).tr('上个月'),
                    ),
                    IconButton(
                      onPressed: () => _shiftMonth(1),
                      icon: const Icon(Icons.chevron_right),
                      tooltip: AppStrings.of(context).tr('下个月'),
                    ),
                    IconButton(
                      onPressed: () => _editBudget(categories: categories),
                      icon: const Icon(Icons.add),
                      tooltip: AppStrings.of(context).tr('新增预算'),
                    ),
                  ],
                ),
                Expanded(
                  child: StreamBuilder<List<Budget>>(
                    stream: s.ledger.watchBudgets(month),
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final budgets = snap.data!;
                      if (budgets.isEmpty) {
                        return ListView(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                          children: [
                            PaperCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(AppStrings.of(context).tr('还没有设置预算'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                  const SizedBox(height: 6),
                                  Text(AppStrings.of(context).tr('设置月度总预算或分类预算，接近 / 超支会提醒'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                  const SizedBox(height: 10),
                                  FilledButton(
                                    onPressed: () => _editBudget(categories: categories),
                                    child: Text(AppStrings.of(context).tr('新增预算')),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            _historyCard(s, t, month),
                          ],
                        );
                      }
                      return StreamBuilder<List<BudgetAlert>>(
                        stream: s.ledger.watchBudgetAlerts(month),
                        builder: (context, alertSnap) {
                          final alerts = {for (final a in (alertSnap.data ?? <BudgetAlert>[])) a.categoryId: a};
                          return ListView(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                            children: [
                              for (final b in budgets)
                                _BudgetCard(
                                  budget: b,
                                  title: b.categoryId == 0 ? AppStrings.of(context).tr('总预算') : (catName[b.categoryId] ?? '${AppStrings.of(context).tr('分类')} ${b.categoryId}'),
                                  alert: alerts[b.categoryId],
                                  spentFuture: s.ledger.spentForCategory(month, b.categoryId),
                                  onTap: () => _editBudget(existing: b, categories: categories),
                                  onDelete: () async {
                                    await s.ledger.deleteBudget(b.id);
                                    s.notifyChanged();
                                  },
                                ),
                              const SizedBox(height: 4),
                              Text(AppStrings.of(context).tr('修改上限将重新计算提醒（去抖标记重置）'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                              const SizedBox(height: 12),
                              _historyCard(s, t, month),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month!.year, _month!.month + delta, 1);
    });
  }

  Widget _historyCard(AppServices s, PaperTheme t, String month) {
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(AppStrings.of(context).tr('预算历史对比（近 4 个月）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
              Text(AppStrings.of(context).tr('支出不含转账/还款'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
            ],
          ),
          const SizedBox(height: 6),
          FutureBuilder<List<BudgetHistoryPoint>>(
            future: s.ledger.budgetHistory(month, months: 4),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(),
                );
              }
              return Column(
                children: [
                  for (final p in snap.data!) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 64,
                            child: Text(
                              p.month,
                              style: TextStyle(fontSize: 12, color: p.month == month ? t.colors.accentStrong : t.colors.hint, fontWeight: p.month == month ? FontWeight.w600 : FontWeight.normal),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              p.totalBudgetCents == null && p.categoryBudgetTotalCents == 0
                                  ? '未设预算 · 支出 ${Money.cents(p.spentCents).format(symbol: true)}'
                                  : '支出 ${Money.cents(p.spentCents).format(symbol: true)} / 总预算 ${p.totalBudgetCents != null ? Money.cents(p.totalBudgetCents!).format(symbol: true) : '—'} · 分类合计 ${Money.cents(p.categoryBudgetTotalCents).format(symbol: true)}',
                              style: TextStyle(fontSize: 12, color: t.colors.text2),
                            ),
                          ),
                          if (p.overCount > 0) PaperBadge(label: '${AppStrings.of(context).tr('超支')} ${p.overCount}', kind: BadgeKind.danger),
                          if (p.nearCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: PaperBadge(label: '${AppStrings.of(context).tr('接近')} ${p.nearCount}', kind: BadgeKind.warn),
                            ),
                          if (p.overCount == 0 && p.nearCount == 0 && (p.totalBudgetCents != null || p.categoryBudgetTotalCents > 0))
                            PaperBadge(label: AppStrings.of(context).tr('正常'), kind: BadgeKind.ok),
                        ],
                      ),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => setState(() {}),
                      child: Text(AppStrings.of(context).tr('刷新对比'), style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    required this.budget,
    required this.title,
    required this.alert,
    required this.spentFuture,
    required this.onTap,
    required this.onDelete,
  });

  final Budget budget;
  final String title;
  final BudgetAlert? alert;
  final Future<int> spentFuture;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PaperCard(
        onTap: onTap,
        child: FutureBuilder<int>(
          future: spentFuture,
          builder: (context, snap) {
            final spent = snap.data ?? 0;
            final limit = budget.limitCents;
            final ratio = limit <= 0 ? 0.0 : spent / limit;
            final over = spent > limit;
            final near = !over && spent * 100 >= limit * 80;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text))),
                    if (over)
                      PaperBadge(label: AppStrings.of(context).tr('已超支'), kind: BadgeKind.danger)
                    else if (near)
                      PaperBadge(label: AppStrings.of(context).tr('接近预算'), kind: BadgeKind.warn)
                    else
                      PaperBadge(label: AppStrings.of(context).tr('正常'), kind: BadgeKind.ok),
                  ],
                ),
                const SizedBox(height: 8),
                PaperProgress(value: ratio),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('${AppStrings.of(context).tr('已用')} ${Money.cents(spent).format(symbol: true)} / ${Money.cents(limit).format(symbol: true)}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                    const Spacer(),
                    if (alert != null && (alert!.nearNotified != null || alert!.overNotified != null))
                      Text(alert!.overNotified != null ? AppStrings.of(context).tr('超支已提醒') : AppStrings.of(context).tr('接近已提醒'), style: TextStyle(fontSize: 11, color: t.colors.accentStrong)),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onDelete,
                    style: TextButton.styleFrom(foregroundColor: t.colors.danger, minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 6)),
                    child: Text(AppStrings.of(context).tr('删除预算'), style: const TextStyle(fontSize: 12)),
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
