import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// T-02 新建/编辑待办：标题必填；截止日填则用于提醒；改 due_at 同事务 reminded=NULL 并重排通知。
class TodoEditPage extends StatefulWidget {
  const TodoEditPage({super.key, this.id});

  final int? id;

  @override
  State<TodoEditPage> createState() => _TodoEditPageState();
}

class _TodoEditPageState extends State<TodoEditPage> {
  AppServices? _s;
  final _titleCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  DateTime? _due;
  String? _repeatRule;
  bool _loading = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s = s;
      if (widget.id != null && !_loaded) {
        _loaded = true;
        _load(s, widget.id!);
      }
    }
  }

  Future<void> _load(AppServices s, int id) async {
    setState(() => _loading = true);
    final todo = await (s.db.select(s.db.todos)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (todo != null) {
        _titleCtrl.text = todo.title;
        _tagsCtrl.text = TagService.decode(todo.tagsJson).join(', ');
        _noteCtrl.text = todo.note ?? '';
        _repeatRule = todo.repeatRule;
        _due = todo.dueAt != null ? DateTime.fromMillisecondsSinceEpoch(todo.dueAt!) : null;
      }
    });
  }

  Future<void> _pickDue() async {
    final now = _s!.clock.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _due ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null) return;
    if (!mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_due ?? DateTime(now.year, now.month, now.day, 9)),
    );
    if (!mounted) return;
    setState(() {
      _due = DateTime(date.year, date.month, date.day, time?.hour ?? 9, time?.minute ?? 0);
    });
  }

  Future<void> _save() async {
    final s = _s!;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('标题不能为空'))));
      return;
    }
    final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    try {
      if (widget.id == null) {
        await s.todo.create(title: title, dueAt: _due, tags: tags, note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(), repeatRule: _repeatRule);
      } else {
        await s.todo.update(
          id: widget.id!,
          title: title,
          dueAt: _due,
          clearDue: _due == null,
          tags: tags,
          note: _noteCtrl.text.trim(),
          repeatRule: _repeatRule,
          clearRepeat: _repeatRule == null,
        );
      }
      s.notifyChanged();
      if (mounted && context.canPop()) context.pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _addSub() async {
    final id = widget.id;
    if (id == null) return;
    final title = _subCtrl.text.trim();
    if (title.isEmpty) return;
    try {
      await _s!.todo.addSubtask(id, title);
      _subCtrl.clear();
      _s!.notifyChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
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
        return '不重复';
    }
  }

  @override
  void dispose() {
    _subCtrl.dispose();
    super.dispose();
  }

  Future<void> _archive() async {
    final s = _s!;
    if (widget.id == null) return;
    await s.todo.archive(widget.id!);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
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
            PageHeader(title: widget.id == null ? AppStrings.of(context).tr('新建待办') : AppStrings.of(context).tr('编辑待办'), showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      children: [
                        FormFieldBox(
                          label: AppStrings.of(context).tr('标题'),
                          child: TextField(controller: _titleCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('例如：交水电费'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('截止日（可空）'),
                          child: PaperCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            onTap: _pickDue,
                            child: Row(
                              children: [
                                Icon(Icons.calendar_today_outlined, size: 16, color: t.colors.text3),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _due == null ? '无截止日' : '${localDate(_due!)} ${_due!.hour.toString().padLeft(2, '0')}:${_due!.minute.toString().padLeft(2, '0')}',
                                    style: TextStyle(fontSize: 14, color: _due == null ? t.colors.hint : t.colors.text),
                                  ),
                                ),
                                if (_due != null)
                                  InkWell(
                                    onTap: () => setState(() => _due = null),
                                    child: Icon(Icons.close, size: 18, color: t.colors.text3),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('标签（逗号分隔）'),
                          child: TextField(controller: _tagsCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('生活, 工作'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('备注（可空）'),
                          child: TextField(controller: _noteCtrl, maxLines: 3, decoration: InputDecoration(hintText: AppStrings.of(context).tr('备注'))),
                        ),
                        FormFieldBox(
                          label: AppStrings.of(context).tr('重复（完成时自动生成下一次）'),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final r in const ['', 'daily', 'weekly', 'monthly', 'yearly'])
                                PaperPill(
                                  label: _repeatLabel(r),
                                  selected: (_repeatRule ?? '') == r,
                                  onTap: () => setState(() => _repeatRule = r.isEmpty ? null : r),
                                ),
                            ],
                          ),
                        ),
                        if (widget.id != null)
                          FormFieldBox(
                            label: AppStrings.of(context).tr('子任务'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                StreamBuilder<List<TodoSubtask>>(
                                  stream: s.todo.watchSubtasks(widget.id!),
                                  builder: (context, subSnap) {
                                    final subs = subSnap.data ?? const <TodoSubtask>[];
                                    if (subs.isEmpty) return Text(AppStrings.of(context).tr('还没有子任务'), style: TextStyle(fontSize: 12, color: t.colors.hint));
                                    return Column(
                                      children: [
                                        for (final sub in subs)
                                          Row(
                                            children: [
                                              Checkbox(
                                                value: sub.done,
                                                onChanged: (v) async {
                                                  await s.todo.toggleSubtask(sub.id, v ?? false);
                                                  s.notifyChanged();
                                                },
                                              ),
                                              Expanded(
                                                child: Text(
                                                  sub.title,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    decoration: sub.done ? TextDecoration.lineThrough : null,
                                                    color: sub.done ? t.colors.hint : t.colors.text,
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                onPressed: () async {
                                                  await s.todo.deleteSubtask(sub.id);
                                                  s.notifyChanged();
                                                },
                                                icon: const Icon(Icons.close, size: 16),
                                                tooltip: AppStrings.of(context).tr('删除子任务'),
                                              ),
                                            ],
                                          ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _subCtrl,
                                        decoration: InputDecoration(hintText: AppStrings.of(context).tr('添加子任务…')),
                                        onSubmitted: (_) => _addSub(),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(onPressed: _addSub, child: Text(AppStrings.of(context).tr('添加'))),
                                  ],
                                ),
                              ],
                            ),
                          )
                        else
                          PaperCard(
                            color: t.colors.accentSoft,
                            child: Text(AppStrings.of(context).tr('保存后可进入编辑添加子任务。'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
                          ),
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Text(AppStrings.of(context).tr('截止日当天 09:00 提醒（未获精确权限则可能略有延迟）；改截止日会重置提醒。'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _save, child: Text(AppStrings.of(context).tr('保存'))),
                        if (widget.id != null) ...[
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: _archive,
                            style: OutlinedButton.styleFrom(foregroundColor: t.colors.danger),
                            child: Text(AppStrings.of(context).tr('归档到回收站')),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
