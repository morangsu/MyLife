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
part 'transaction_edit_page_actions.dart';
part 'transaction_edit_page_sections.dart';

/// L-02 记一笔 / L-03 编辑 / L-04 退款录入。
/// 金额走 Money.parse（最多 2 位小数、上限 1×10^12 分）；方向不提供 transfer（还款走 C-05）。
class TransactionEditPage extends StatefulWidget {
  const TransactionEditPage({super.key, this.id, this.refundOfId});

  final int? id;
  final int? refundOfId;

  @override
  State<TransactionEditPage> createState() => _TransactionEditPageState();
}

class _TransactionEditPageState extends State<TransactionEditPage> {
  AppServices? _s;
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  String _kind = 'expense';
  int? _categoryId;
  DateTime? _date;
  bool _asRepayable = false;
  bool _loaded = false;
  bool _loading = false;
  Transaction? _original;
  Transaction? _existing;
  List<Category> _categories = const [];

  bool get _isRefund => widget.refundOfId != null;
  bool get _isEdit => widget.id != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      _date ??= s.clock.now();
      if (!_loaded) {
        _loaded = true;
        _init(s);
      }
    }
  }

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _init(AppServices s) => TransactionEditPageActions(this).initImpl(s);
  Future<void> _reloadCategories() => TransactionEditPageActions(this).reloadCategoriesImpl();
  Future<void> _openCategories() => TransactionEditPageActions(this).openCategoriesImpl();
  Future<void> _pickDate() => TransactionEditPageActions(this).pickDateImpl();
  Future<void> _save() => TransactionEditPageActions(this).saveImpl();
  Widget _quickExpenseAction(BuildContext context, {required IconData icon, required String label, required VoidCallback onTap}) =>
      TransactionEditPageSections(this).quickExpenseActionImpl(context, icon: icon, label: label, onTap: onTap);

  @override
  Widget build(BuildContext context) => TransactionEditPageSections(this).buildImpl(context);
}
