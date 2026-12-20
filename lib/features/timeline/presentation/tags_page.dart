import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// TL-02 标签管理：tags 字典与 tags_json 双写；重命名/删除同事务同步所有实体。
class TagsPage extends StatefulWidget {
  const TagsPage({super.key});

  @override
  State<TagsPage> createState() => _TagsPageState();
}

class _TagsPageState extends State<TagsPage> {
  AppServices? _s;
  Future<List<_TagRow>>? _future;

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

  Future<List<_TagRow>> _load(AppServices s) async {
    final names = await s.tags.allNames();
    final txns = await s.db.select(s.db.transactions).get();
    final todos = await s.db.select(s.db.todos).get();
    final journals = await s.db.select(s.db.journals).get();
    final counts = <String, int>{};
    void count(String json) {
      for (final t in TagService.decode(json)) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }

    for (final x in txns) {
      if (x.deletedAt == null) count(x.tagsJson);
    }
    for (final x in todos) {
      if (x.deletedAt == null) count(x.tagsJson);
    }
    for (final x in journals) {
      if (x.deletedAt == null) count(x.tagsJson);
    }
    final out = [for (final n in names) _TagRow(name: n, count: counts[n] ?? 0)];
    out.sort((a, b) => b.count.compareTo(a.count));
    return out;
  }

  Future<void> _rename(_TagRow row) async {
    final s = _s!;
    final ctrl = TextEditingController(text: row.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('重命名标签')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: ctrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('新名称'))),
            const SizedBox(height: 8),
            Text(AppStrings.of(context).tr('重命名会同步更新所有使用该标签的记录。'), style: TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('确认'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.tags.rename(row.name, ctrl.text);
      s.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _delete(_TagRow row) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${AppStrings.of(context).tr('删除标签“')}${row.name}？'),
        content: Text(AppStrings.of(context).tr('会从所有使用该标签的记录中移除，再删除字典行；不会删除记录本身。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PaperTheme.of(ctx).colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.of(context).tr('删除')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.tags.remove(row.name);
    s.notifyChanged();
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
              title: AppStrings.of(context).tr('标签管理'),
              showBack: true,
              actions: [
                IconButton(
                  onPressed: () async {
                    final ctrl = TextEditingController();
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(AppStrings.of(context).tr('新建标签')),
                        content: TextField(controller: ctrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('标签名称'))),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.of(context).tr('取消'))),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppStrings.of(context).tr('保存'))),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await s.tags.sync([ctrl.text]);
                      s.notifyChanged();
                    }
                  },
                  icon: const Icon(Icons.add),
                  tooltip: AppStrings.of(context).tr('新建标签'),
                ),
              ],
            ),
            Expanded(
              child: FutureBuilder<List<_TagRow>>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final rows = snap.data!;
                  if (rows.isEmpty) {
                    return EmptyState(title: AppStrings.of(context).tr('还没有标签'), hint: AppStrings.of(context).tr('记账、待办、日记里都可以添加标签'), icon: Icons.sell_outlined);
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: Column(
                          children: [
                            for (final r in rows)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Icon(Icons.sell_outlined, size: 16, color: t.colors.text3),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(r.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                                          Text('${AppStrings.of(context).tr('使用 ')}${r.count}${AppStrings.of(context).tr(' 次')}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                                        ],
                                      ),
                                    ),
                                    TextButton(onPressed: () => _rename(r), child: Text(AppStrings.of(context).tr('重命名'), style: const TextStyle(fontSize: 12))),
                                    TextButton(
                                      onPressed: () => _delete(r),
                                      style: TextButton.styleFrom(foregroundColor: t.colors.danger),
                                      child: Text(AppStrings.of(context).tr('删除'), style: const TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                              ),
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
}

class _TagRow {
  final String name;
  final int count;
  const _TagRow({required this.name, required this.count});
}
