part of 'todo_edit_page.dart';

/// 待办编辑页：加载、日期选择、保存、子任务与归档等状态动作（从页面拆出）。
extension _TodoEditPageActions on _TodoEditPageState {
  Future<void> loadImpl(AppServices s, int id) async {
    applyState(() => _loading = true);
    final todo = await (s.db.select(s.db.todos)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!mounted) return;
    applyState(() {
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

  Future<void> pickDueImpl() async {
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
    applyState(() {
      _due = DateTime(date.year, date.month, date.day, time?.hour ?? 9, time?.minute ?? 0);
    });
  }

  Future<void> saveImpl() async {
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

  Future<void> addSubImpl() async {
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

  Future<void> archiveImpl() async {
    final s = _s!;
    if (widget.id == null) return;
    await s.todo.archive(widget.id!);
    s.notifyChanged();
    if (mounted && context.canPop()) context.pop();
  }
}
