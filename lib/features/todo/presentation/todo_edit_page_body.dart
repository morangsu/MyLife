part of 'todo_edit_page.dart';

/// 待办编辑页：表单主体 UI（从页面拆出）。
extension _TodoEditPageBody on _TodoEditPageState {
  Widget buildImpl(BuildContext context) {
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
                                    onTap: () => applyState(() => _due = null),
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
                                  label: _TodoEditPageState._repeatLabel(r),
                                  selected: (_repeatRule ?? '') == r,
                                  onTap: () => applyState(() => _repeatRule = r.isEmpty ? null : r),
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
