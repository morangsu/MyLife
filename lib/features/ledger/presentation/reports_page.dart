import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ledger_repository.dart';

/// L-07 报表统计：只统计 kind∈{income,expense}；占比用万分比整数；
/// 净额 = 支出 − 关联退款（默认毛额）；信用卡还款按 transfer 单独汇总。
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  AppServices? _s;
  DateTime? _month;
  bool _netView = false;
  Future<_Report>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _month ??= startOfMonth(s.clock.now());
      _future = _load(s);
    }
  }

  Future<_Report> _load(AppServices s) async {
    final month = monthKey(_month!);
    final summary = await s.ledger.summaryForMonth(month);
    final breakdown = await s.ledger.expenseByCategory(month);
    final cats = await (s.db.select(s.db.categories)).get();
    final repayments = await s.ledger.creditCardRepaymentTotal(month);
    return _Report(summary: summary, breakdown: breakdown, categories: cats, repaymentCents: repayments);
  }

  void _shift(int delta) {
    final m = _month!;
    setState(() {
      _month = DateTime(m.year, m.month + delta);
      _future = _load(_s!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('报表统计'), subtitle: monthKey(_month!), showBack: true),
            Expanded(
              child: FutureBuilder<_Report>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final r = snap.data!;
                  final catName = {for (final c in r.categories) c.id: c.name};
                  final entries = r.breakdown.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
                  final total = r.summary.expenseCents;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      Row(
                        children: [
                          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
                          Expanded(
                            child: Center(
                              child: Text('${_month!.year}${AppStrings.of(context).tr('年')}${_month!.month}${AppStrings.of(context).tr('月')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text2)),
                            ),
                          ),
                          IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
                        ],
                      ),
                      PaperCard(
                        child: Row(
                          children: [
                            Expanded(child: StatBlock(value: Money.cents(r.summary.incomeCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('收入'), color: t.colors.success)),
                            Expanded(child: StatBlock(value: Money.cents(r.summary.expenseCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('支出'))),
                            Expanded(child: StatBlock(value: Money.cents(r.summary.balanceCents < 0 ? 0 : r.summary.balanceCents).format(symbol: true, thousands: true), label: AppStrings.of(context).tr('结余'), color: t.colors.accentStrong)),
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
                                Text(AppStrings.of(context).tr('分类占比'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                const Spacer(),
                                PaperPill(label: AppStrings.of(context).tr('毛额'), selected: !_netView, onTap: () => setState(() => _netView = false)),
                                const SizedBox(width: 6),
                                PaperPill(label: AppStrings.of(context).tr('净额'), selected: _netView, onTap: () => setState(() => _netView = true)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (entries.isEmpty)
                              Text(AppStrings.of(context).tr('该时间段无支出数据'), style: TextStyle(fontSize: 12, color: t.colors.hint))
                            else
                              for (final e in entries)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: Row(
                                    children: [
                                      Expanded(child: Text(e.key == null ? AppStrings.of(context).tr('未分类') : (catName[e.key] ?? AppStrings.of(context).tr('未知分类')), style: TextStyle(fontSize: 13, color: t.colors.text))),
                                      Text(
                                        total == 0 ? '0.0%' : '${((e.value * 10000) ~/ total) / 100}%',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colors.text2),
                                      ),
                                      const SizedBox(width: 12),
                                      MoneyText(Money.cents(e.value).format(), size: 13),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppStrings.of(context).tr('净额视图'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            const SizedBox(height: 4),
                            Text(AppStrings.of(context).tr('净支出 = 支出 − 关联退款；默认报表仍为毛额。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            const SizedBox(height: 8),
                            _kv(t, AppStrings.of(context).tr('支出（毛额）'), Money.cents(r.summary.expenseCents).format()),
                            _kv(t, AppStrings.of(context).tr('关联退款'), Money.cents(r.summary.refundCents).format()),
                            _kv(t, AppStrings.of(context).tr('净支出'), Money.cents(r.summary.netExpenseCents < 0 ? 0 : r.summary.netExpenseCents).format(), highlight: true),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppStrings.of(context).tr('信用卡还款（不计收支）'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            const SizedBox(height: 4),
                            Text(AppStrings.of(context).tr('按 kind=transfer AND subtype=credit_card_repayment 汇总，与支出统计物理隔离。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                            const SizedBox(height: 8),
                            _kv(t, AppStrings.of(context).tr('本月还款'), Money.cents(r.repaymentCents).format(), highlight: true),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(PaperTheme t, String k, String v, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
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

class _Report {
  final LedgerSummary summary;
  final Map<int?, int> breakdown;
  final List<Category> categories;
  final int repaymentCents;

  const _Report({required this.summary, required this.breakdown, required this.categories, required this.repaymentCents});
}
