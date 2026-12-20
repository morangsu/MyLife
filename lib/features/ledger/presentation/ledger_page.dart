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
part 'ledger_page_actions.dart';
part 'ledger_page_sections.dart';
part 'ledger_page_transaction_list.dart';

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

  void _refresh() => LedgerPageActions(this).refreshImpl();

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  void _shiftMonth(int delta) => LedgerPageActions(this).shiftMonthImpl(delta);
  Future<_LedgerOverview> _overviewFor(String month) => LedgerPageActions(this).overviewForImpl(month);
  Future<_LedgerOverview> _loadOverview(String month) async => LedgerPageActions(this).loadOverviewImpl(month);

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Widget _buildOverviewSection(BuildContext context, PaperTheme t, AppServices s, String month) =>
      LedgerPageSections(this).buildOverviewSectionImpl(context, t, s, month);
  Widget _buildTransactionList(BuildContext context, PaperTheme t, AppServices s, String month) =>
      LedgerPageSections(this).buildTransactionListImpl(context, t, s, month);

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final month = monthKey(_month!);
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
                  _buildOverviewSection(context, t, s, month),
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
                  _buildTransactionList(context, t, s, month),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}