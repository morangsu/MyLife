import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../domain/food_catalog.dart';
part 'food_library_page_actions.dart';
part 'food_library_page_body.dart';
part 'food_library_page_dialog.dart';

/// 本地食物库：内置常见食物（只读参考值）+ 自定义食物（增改软删）。纯本地，无网络查询。
class FoodLibraryPage extends StatefulWidget {
  const FoodLibraryPage({super.key});

  @override
  State<FoodLibraryPage> createState() => _FoodLibraryPageState();
}

class _FoodLibraryPageState extends State<FoodLibraryPage> {
  AppServices? _s;
  List<FoodOption> _foods = const [];
  bool _loading = true;

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => unawaited(_load());

  Future<void> _load() => _FoodLibraryPageActions(this).loadImpl();

  static String _fmt(double? v) => v == null ? '—' : (v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1));

  Future<void> _add() => _FoodLibraryPageActions(this).addImpl();

  Future<void> _edit(FoodOption food) => _FoodLibraryPageActions(this).editImpl(food);

  Future<void> _delete(FoodOption food) => _FoodLibraryPageActions(this).deleteImpl(food);

  Widget _foodRow(PaperTheme t, FoodOption f, {Widget? trailing, VoidCallback? onTap}) =>
      _FoodLibraryPageBody(this).foodRowImpl(t, f, trailing: trailing, onTap: onTap);

  @override
  Widget build(BuildContext context) => _FoodLibraryPageBody(this).buildImpl(context);
}
