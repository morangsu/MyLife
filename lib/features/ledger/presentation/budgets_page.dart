import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/ledger_repository.dart';

part 'budgets_page_sections.dart';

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

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _editBudget({Budget? existing, required List<Category> categories}) =>
      editBudgetImpl(existing: existing, categories: categories);

  @override
  Widget build(BuildContext context) => buildPageImpl(context);

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month!.year, _month!.month + delta, 1);
    });
  }

  Widget _historyCard(AppServices s, PaperTheme t, String month) => historyCardImpl(s, t, month);
}
