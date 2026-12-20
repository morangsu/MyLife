import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// T-01 待办列表：基础清单 + 截止日 + 到期提醒；未完成/已完成/已归档。
class TodoListPage extends StatefulWidget {
  const TodoListPage({super.key});

  @override
  State<TodoListPage> createState() => _TodoListPageState();
}

class _TodoListPageState extends State<TodoListPage> {
  AppServices? _s;
  String _tab = 'open';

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

  Future<void> _toggle(Todo todo, bool done) async {
    final s = _s!;
    await s.todo.toggleDone(todo.id, done);
    s.notifyChanged();
  }

  static String _repeatLabel(String r) {
    switch (r) {
      case 'daily':
        return '每天';
      case 'weekly':
        return '每周';
      case 'monthly':
        return '每月';
      case 'yearly':
        return '每年';
      default:
        return r;
    }
  }

  Future<void> _archive(Todo todo) async {
    final s = _s!;
    await s.todo.archive(todo.id);
    s.notifyChanged();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppStrings.of(context).tr('已归档到回收站')),
        action: SnackBarAction(
          label: AppStrings.of(context).tr('撤销'),
          onPressed: () async {
            await s.todo.restore(todo.id);
            s.notifyChanged();
          },
        ),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final now = s.clock.now();
    final stream = _tab == 'archived' ? s.todo.watchDeleted() : s.todo.watchAll();
    return Scaffold(
      backgroundColor: t.colors.bg,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton(
          onPressed: () => context.push('/todo/new'),
          tooltip: AppStrings.of(context).tr('新建待办'),
          child: const Icon(Icons.add),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('待办')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PaperPill(label: AppStrings.of(context).tr('未完成'), selected: _tab == 'open', onTap: () => setState(() => _tab = 'open')),
                  PaperPill(label: AppStrings.of(context).tr('已完成'), selected: _tab == 'done', onTap: () => setState(() => _tab = 'done')),
                  PaperPill(label: AppStrings.of(context).tr('已归档'), selected: _tab == 'archived', onTap: () => setState(() => _tab = 'archived')),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<List<Todo>>(
                stream: stream,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  var list = snap.data!;
                  if (_tab == 'open') list = list.where((x) => !x.done).toList();
                  if (_tab == 'done') list = list.where((x) => x.done).toList();
                  if (list.isEmpty) {
                    return EmptyState(
                      title: _tab == 'archived' ? AppStrings.of(context).tr('回收站是空的') : (_tab == 'done' ? AppStrings.of(context).tr('还没有完成的待办') : AppStrings.of(context).tr('还没有待办')),
                      hint: _tab == 'open' ? AppStrings.of(context).tr('点击右下角新建一条待办') : null,
                      icon: Icons.check_box_outlined,
                      action: _tab == 'open'
                          ? FilledButton(onPressed: () => context.push('/todo/new'), child: Text(AppStrings.of(context).tr('新建待办')))
                          : null,
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final td = list[i];
                      final due = td.dueAt != null ? DateTime.fromMillisecondsSinceEpoch(td.dueAt!) : null;
                      final overdue = due != null && !td.done && due.isBefore(now);
                      final tags = TagService.decode(td.tagsJson);
                      return PaperCard(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        onTap: _tab == 'archived' ? null : () => context.push('/todo/${td.id}/edit'),
                        child: Row(
                          children: [
                            if (_tab == 'archived')
                              IconButton(
                                onPressed: () async {
                                  await s.todo.restore(td.id);
                                  s.notifyChanged();
                                },
                                icon: const Icon(Icons.restore),
                                tooltip: AppStrings.of(context).tr('恢复'),
                              )
                            else
                              Checkbox(
                                value: td.done,
                                onChanged: (v) => _toggle(td, v ?? false),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    td.title,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: td.done ? t.colors.hint : t.colors.text,
                                      decoration: td.done ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                  FutureBuilder<List<TodoSubtask>>(
                                    future: s.todo.subtasksFor(td.id),
                                    builder: (context, subSnap) {
                                      final subs = subSnap.data ?? const <TodoSubtask>[];
                                      if (td.repeatRule == null && subs.isEmpty) return const SizedBox.shrink();
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Row(
                                          children: [
                                            if (td.repeatRule != null) PaperBadge(label: '${AppStrings.of(context).tr('重复：')}${AppStrings.of(context).tr(_repeatLabel(td.repeatRule!))}', kind: BadgeKind.accent),
                                            if (subs.isNotEmpty)
                                              Padding(
                                                padding: const EdgeInsets.only(left: 6),
                                                child: Text('${AppStrings.of(context).tr('子任务')} ${subs.where((x) => x.done).length}/${subs.length}', style: TextStyle(fontSize: 11, color: t.colors.hint)),
                                              ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  if (due != null || tags.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Row(
                                        children: [
                                          if (due != null)
                                            Text(
                                              '${overdue ? AppStrings.of(context).tr('已逾期 · ') : ''}${localDate(due)} ${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}',
                                              style: TextStyle(fontSize: 12, color: overdue ? t.colors.danger : t.colors.hint),
                                            ),
                                          if (tags.isNotEmpty)
                                            Padding(
                                              padding: const EdgeInsets.only(left: 8),
                                              child: Text(tags.map((e) => '#$e').join(' '), style: TextStyle(fontSize: 11, color: t.colors.accentStrong)),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_tab == 'done')
                              TextButton(
                                onPressed: () => _archive(td),
                                child: Text(AppStrings.of(context).tr('归档'), style: TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                      );
                    },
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
