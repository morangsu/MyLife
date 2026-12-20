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
import '../../semantic/domain/embedder.dart';
part 'transaction_detail_page_actions.dart';
part 'transaction_detail_page_sections.dart';

/// L-03 账目详情 / 编辑：来源 / AI 标识只读；删除为软删；退款仅对 kind=expense 开放。
class TransactionDetailPage extends StatefulWidget {
  const TransactionDetailPage({super.key, required this.id});

  final int id;

  @override
  State<TransactionDetailPage> createState() => _TransactionDetailPageState();
}

class _TransactionDetailPageState extends State<TransactionDetailPage> {
  AppServices? _s;
  Future<_Detail?>? _future;
  Future<List<SemanticHit>>? _sim;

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

  void _refresh() => TransactionDetailPageActions(this).refreshImpl();

  Future<_Detail?> _load(AppServices s) => TransactionDetailPageActions(this).loadImpl(s);
  Future<List<SemanticHit>> _loadSimilar(AppServices s, Transaction txn) => TransactionDetailPageActions(this).loadSimilarImpl(s, txn);
  Future<void> _delete() => TransactionDetailPageActions(this).deleteImpl();

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  Widget build(BuildContext context) => TransactionDetailPageSections(this).buildImpl(context);

  Widget _kv(PaperTheme t, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 72, child: Text(k, style: TextStyle(fontSize: 13, color: t.colors.hint))),
          Expanded(child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colors.text))),
        ],
      ),
    );
  }

  static String _kindLabel(String kind) {
    switch (kind) {
      case 'income':
        return '收入';
      case 'expense':
        return '支出';
      case 'transfer':
        return '转账';
      default:
        return kind;
    }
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

class _Detail {
  final Transaction txn;
  final String? categoryName;
  final int refundedCents;
  final Invoice? invoice;

  const _Detail({required this.txn, required this.categoryName, required this.refundedCents, this.invoice});
}
