part of 'journal_edit_page.dart';

/// 日记编辑页：加载/草稿防抖/保存/离开确认等状态动作与编辑区 UI（从页面拆出）。
extension JournalEditPageParts on _JournalEditPageState {
  Future<void> loadImpl(AppServices s) async {
    final existing = await s.journal.getByDate(_date);
    final draft = await s.journal.getDraft(_date);
    var content = existing?.content ?? '';
    var tags = existing != null ? TagService.decode(existing.tagsJson) : <String>[];
    var mood = existing?.mood;
    var energy = existing?.energy;
    var restored = false;
    if (draft != null &&
        (draft.content != content || draft.tags.join(',') != tags.join(',') || draft.mood != mood || draft.energy != energy)) {
      content = draft.content;
      tags = draft.tags;
      mood = draft.mood;
      energy = draft.energy;
      restored = true;
    }
    if (!mounted) return;
    _loading = true;
    if (content.isNotEmpty) _contentCtrl.text = content;
    if (tags.isNotEmpty) _tagsCtrl.text = tags.join(', ');
    _loading = false;
    applyState(() {
      _mood = mood;
      _energy = energy;
      if (restored) {
        _draftRestored = true;
        _dirty = true;
      }
    });
    if (restored) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('已恢复上次未保存的草稿'))));
    }
  }

  void onChangedImpl() {
    if (_loading || !_loaded || _saved || _saving) return;
    if (!_dirty) applyState(() => _dirty = true);
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 800), _flushDraft);
  }

  Future<void> flushDraftImpl() async {
    final s = _s;
    if (s == null || !_loaded || _saved) return;
    final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    try {
      await s.journal.saveDraft(_date, content: _contentCtrl.text, tags: tags, mood: _mood, energy: _energy);
    } catch (_) {}
  }

  void setMetaImpl(VoidCallback fn) {
    if (!_loaded || _saved) return;
    applyState(() {
      fn();
      _dirty = true;
    });
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 800), _flushDraft);
  }

  Future<void> saveImpl() async {
    final s = _s!;
    _draftTimer?.cancel();
    applyState(() => _saving = true);
    try {
      final tags = _tagsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      await s.journal.saveForDate(date: _date, content: _contentCtrl.text, tags: tags, mood: _mood, energy: _energy);
      await s.journal.clearDraft(_date);
      s.notifyChanged();
      if (mounted) {
        applyState(() {
          _saving = false;
          _dirty = false;
          _saved = true;
        });
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/journal');
        }
      }
    } catch (e) {
      if (mounted) {
        applyState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> confirmLeaveImpl() async {
    if (_saving) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.of(context).tr('有未保存的改动')),
        content: Text(AppStrings.of(context).tr('草稿会自动保留在本机，离开前也可以直接保存。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'cancel'), child: Text(AppStrings.of(context).tr('继续编辑'))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'discard'), child: Text(AppStrings.of(context).tr('放弃改动'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(AppStrings.of(context).tr('保存并离开'))),
        ],
      ),
    );
    if (!mounted || action == null || action == 'cancel') return;
    if (action == 'save') {
      await _save();
      return;
    }
    final s = _s!;
    _draftTimer?.cancel();
    await s.journal.clearDraft(_date);
    if (!mounted) return;
    applyState(() {
      _dirty = false;
      _saved = true;
    });
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/journal');
    }
  }

  Widget buildEditorBodyImpl(BuildContext context, PaperTheme t) {
    return Column(
      children: [
        PageHeader(
          title: AppStrings.of(context).tr('写日记'),
          subtitle: _dirty ? '$_date · 草稿自动保存' : _date,
          showBack: true,
          actions: [
            TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr('AI 写日记草稿将在 M2 开放')))),
              child: Text(AppStrings.of(context).tr('AI 草稿 (M2)'), style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
            children: [
              if (_draftRestored)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PaperCard(
                    color: t.colors.accentSoft,
                    child: Row(
                      children: [
                        Expanded(child: Text(AppStrings.of(context).tr('已恢复上次未保存的草稿（保存后清除草稿）'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong))),
                        TextButton(onPressed: () => applyState(() => _draftRestored = false), child: Text(AppStrings.of(context).tr('知道了'), style: const TextStyle(fontSize: 12))),
                      ],
                    ),
                  ),
                ),
              PaperCard(
                child: TextField(
                  controller: _contentCtrl,
                  maxLines: 12,
                  minLines: 8,
                  style: TextStyle(fontSize: 15, height: 1.9, color: t.colors.text),
                  decoration: InputDecoration(
                    hintText: AppStrings.of(context).tr('今天发生了什么…'),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FormFieldBox(
                label: AppStrings.of(context).tr('标签（逗号分隔）'),
                child: TextField(controller: _tagsCtrl, decoration: InputDecoration(hintText: AppStrings.of(context).tr('日常, 心情'))),
              ),
              FormFieldBox(
                label: AppStrings.of(context).tr('心情'),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in JournalRepository.moodEmojis.entries)
                      PaperPill(
                        label: '${e.value} ${_JournalEditPageState._moodLabel(e.key)}',
                        selected: _mood == e.key,
                        onTap: () => _setMeta(() => _mood = _mood == e.key ? null : e.key),
                      ),
                  ],
                ),
              ),
              FormFieldBox(
                label: AppStrings.of(context).tr('精力（1–5）'),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 1; i <= 5; i++)
                      PaperPill(
                        label: '$i',
                        selected: _energy == i,
                        onTap: () => _setMeta(() => _energy = _energy == i ? null : i),
                      ),
                  ],
                ),
              ),
              PaperCard(
                color: t.colors.accentSoft,
                child: Text(AppStrings.of(context).tr('一天一篇：该日已有日记将打开并覆盖编辑，不会重复新建；输入自动保存草稿。'), style: TextStyle(fontSize: 12, color: t.colors.accentStrong)),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? '保存中…' : '保存'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
