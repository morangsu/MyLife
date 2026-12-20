import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/database/database.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// L-05 分类管理：只归档不物理删（RFC-025）；归档后不再出现在选择器，历史记录保留分类名。
class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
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

  Future<void> _add() async {
    final s = _s!;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('新增分类')),
        content: TextField(controller: ctrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('分类名称'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('保存'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.ledger.addCategory(ctrl.text);
      s.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _rename(Category c) async {
    final s = _s!;
    final ctrl = TextEditingController(text: c.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('重命名分类')),
        content: TextField(controller: ctrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('分类名称'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('保存'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.ledger.renameCategory(c.id, ctrl.text);
      s.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('分类管理'),
              showBack: true,
              actions: [IconButton(onPressed: _add, icon: const Icon(Icons.add), tooltip: AppStrings.of(context).tr('新增分类'))],
            ),
            Expanded(
              child: StreamBuilder<List<Category>>(
                stream: s.ledger.watchCategories(includeArchived: true),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return EmptyState(
                      title: AppStrings.of(context).tr('还没有分类'),
                      hint: AppStrings.of(context).tr('先建一个分类，记账时就能选择'),
                      icon: Icons.category_outlined,
                      action: FilledButton(onPressed: _add, child: Text(AppStrings.of(context).tr('新增分类'))),
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: Column(
                          children: [
                            for (final c in list)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(c.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.archivedAt != null ? t.colors.hint : t.colors.text)),
                                          if (c.archivedAt != null) Text(AppStrings.of(context).tr('已归档'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                        ],
                                      ),
                                    ),
                                    TextButton(onPressed: () => _rename(c), child: Text(AppStrings.of(context).tr('重命名'), style: const TextStyle(fontSize: 12))),
                                    if (c.archivedAt == null)
                                      TextButton(
                                        onPressed: () async {
                                          await s.ledger.archiveCategory(c.id);
                                          s.notifyChanged();
                                        },
                                        style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                        child: Text(AppStrings.of(context).tr('归档'), style: const TextStyle(fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(AppStrings.of(context).tr('归档后该分类不再可选，历史记录保留分类名。'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: t.colors.hint)),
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
}
