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
part 'bill_detail_page_actions.dart';
part 'bill_detail_page_sections.dart';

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

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<_BillData?> _load(AppServices s) => BillDetailPageActions(this).loadImpl(s);

  Future<void> _edit(_BillData data) => BillDetailPageActions(this).editImpl(data);

  Future<void> _pay(_BillData data) => BillDetailPageActions(this).payImpl(data);

  Future<void> _delete(_BillData data) => BillDetailPageActions(this).deleteImpl(data);

  @override
  Widget build(BuildContext context) => BillDetailPageSections(this).buildImpl(context);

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
