import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// J-03 日记查看：只读查看；source=ai 显示“AI 生成”标识；可编辑或删除（软删）。
class JournalViewPage extends StatefulWidget {
  const JournalViewPage({super.key, required this.date});

  final String date;

  @override
  State<JournalViewPage> createState() => _JournalViewPageState();
}

class _JournalViewPageState extends State<JournalViewPage> {
  AppServices? _s;
  Future<Journal?>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      _future = s.journal.getByDate(widget.date);
    }
  }

  void _refresh() {
    if (mounted) {
      final next = _s!.journal.getByDate(widget.date);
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

  Future<void> _delete(Journal j) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('删除这篇日记？')),
        content: Text(AppStrings.of(context).tr('删除后进入回收站，30 天后物理删除。')),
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
    await s.journal.softDelete(j.id);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: FutureBuilder<Journal?>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final j = snap.data;
            if (j == null) {
              return Column(
                children: [
                  PageHeader(title: AppStrings.of(context).tr('日记'), showBack: true),
                  Expanded(
                    child: EmptyState(
                      title: AppStrings.of(context).tr('这一天还没有日记'),
                      icon: Icons.menu_book_outlined,
                      action: FilledButton(
                        onPressed: () => context.push('/journal/edit?date=${widget.date}'),
                        child: Text(AppStrings.of(context).tr('写日记')),
                      ),
                    ),
                  ),
                ],
              );
            }
            final tags = TagService.decode(j.tagsJson);
            return Column(
              children: [
                PageHeader(
                  title: j.localDate,
                  showBack: true,
                  actions: [
                    IconButton(
                      onPressed: () => context.push('/journal/edit?date=${j.localDate}'),
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: AppStrings.of(context).tr('编辑'),
                    ),
                    IconButton(
                      onPressed: () => _delete(j),
                      icon: const Icon(Icons.delete_outline),
                      tooltip: AppStrings.of(context).tr('删除'),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    children: [
                      PaperCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              children: [
                                PaperBadge(label: j.source == 'ai' ? AppStrings.of(context).tr('AI 生成') : AppStrings.of(context).tr('手动'), kind: j.aiGenerated ? BadgeKind.accent : BadgeKind.neutral),
                              ],
                            ),
                            const Divider(height: 24),
                            Text(j.content.isEmpty ? AppStrings.of(context).tr('（空白）') : j.content, style: TextStyle(fontSize: 15, height: 1.9, color: t.colors.text)),
                            if (tags.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Wrap(
                                  spacing: 8,
                                  children: [for (final tag in tags) Text('#$tag', style: TextStyle(fontSize: 12, color: t.colors.accentStrong))],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (j.aiGenerated)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(AppStrings.of(context).tr('由 AI 生成，可编辑或删除；删除由用户触发，不算 AI 删除。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        ),
                    ],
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
