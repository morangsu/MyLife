part of 'ai_chat_page.dart';

/// AI 对话页：配置刷新、历史恢复、发送/取消/确认/撤销/选字段等状态动作（从页面拆出）。
extension AiChatPageActions on _AiChatPageState {
  Future<void> refreshConfigImpl(AppServices s) async {
    try {
      final cfg = await s.aiConfigStore.loadConfig();
      if (mounted) applyState(() => _aiConfig = cfg);
    } catch (_) {}
  }

  Future<void> restoreHistoryImpl(AppServices s) async {
    try {
      final list = await s.aiHistory.load();
      if (!mounted || list.isEmpty) return;
      applyState(() {
        _entries.addAll([
          for (final e in list)
            _ChatEntry(
              fromUser: e.fromUser,
              text: e.text,
              actions: e.actions,
              pending: e.pending,
              fallback: e.fallback,
              usage: e.usage,
            ),
        ]);
      });
      _scrollBottom();
    } catch (_) {}
  }

  Future<void> persistImpl() async {
    try {
      await _s!.aiHistory.save([
        for (final e in _entries)
          AiChatHistoryEntry(
            fromUser: e.fromUser,
            text: e.text,
            actions: e.actions,
            pending: e.pending,
            fallback: e.fallback,
            usage: e.usage,
          ),
      ]);
    } catch (_) {}
  }

  void scrollBottomImpl() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  Future<void> sendImpl([String? preset]) async {
    final s = context.services;
    final text = (preset ?? _ctrl.text).trim();
    if (text.isEmpty || _sending) return;
    _ctrl.clear();
    final history = <AiChatMessage>[
      for (final e in _entries) AiChatMessage(role: e.fromUser ? 'user' : 'assistant', content: e.text),
    ];
    try {
      _aiConfig = await s.aiConfigStore.loadConfig();
    } catch (_) {}
    final token = AiCancelToken();
    applyState(() {
      _entries.add(_ChatEntry(fromUser: true, text: text));
      _sending = true;
      _cancelling = false;
      _cancelToken = token;
      _streamingText = '';
    });
    _scrollBottom();
    await _persist();
    try {
      await for (final ev in s.aiChat.sendStream(text, history: history, cancelToken: token)) {
        if (!mounted) return;
        if (ev is AiChatStreamDelta) {
          applyState(() => _streamingText += ev.text);
          _scrollBottom();
        } else if (ev is AiChatStreamDone) {
          final reply = ev.reply;
          applyState(() {
            _entries.add(_ChatEntry(
              fromUser: false,
              text: reply.reply,
              actions: reply.actions,
              pending: reply.pendingActions,
              fallback: reply.fallback,
              usage: reply.usage,
            ));
            _sending = false;
            _cancelling = false;
            _cancelToken = null;
            _streamingText = '';
          });
          await _persist();
          _scrollBottom();
          return;
        } else if (ev is AiChatStreamCancelled) {
          final partial = (ev.partialText.isNotEmpty ? ev.partialText : _streamingText).trim();
          final content = partial.isEmpty ? AppStrings.of(context).tr('已取消生成。') : '$partial\n\n（已取消生成）';
          applyState(() {
            _entries.add(_ChatEntry(fromUser: false, text: content, fallback: true));
            _sending = false;
            _cancelling = false;
            _cancelToken = null;
            _streamingText = '';
          });
          await _persist();
          _scrollBottom();
          return;
        }
      }
      if (!mounted) return;
      if (_sending) {
        applyState(() {
          _entries.add(_ChatEntry(fromUser: false, text: AppStrings.of(context).tr('AI 未返回完整结果，请重试。'), fallback: true));
          _sending = false;
          _cancelling = false;
          _cancelToken = null;
          _streamingText = '';
        });
        await _persist();
      }
    } catch (e) {
      if (!mounted) return;
      final partial = _streamingText.trim();
      final cancelled = token.isCancelled;
      final msg = cancelled
          ? (partial.isEmpty ? AppStrings.of(context).tr('已取消生成。') : '$partial\n\n（已取消生成）')
          : '${AppStrings.of(context).tr('AI 调用失败：')}$e';
      applyState(() {
        _entries.add(_ChatEntry(fromUser: false, text: msg, fallback: true));
        _sending = false;
        _cancelling = false;
        _cancelToken = null;
        _streamingText = '';
      });
      await _persist();
      _scrollBottom();
    }
  }

  void cancelImpl() {
    if (!_sending || _cancelling) return;
    applyState(() => _cancelling = true);
    _cancelToken?.cancel();
  }

  Future<void> confirmPendingImpl(int index) async {
    final s = _s!;
    if (index < 0 || index >= _entries.length) return;
    final entry = _entries[index];
    if (entry.pending.isEmpty) return;
    final outcomes = await s.aiChat.executeActions(entry.pending);
    s.notifyChanged();
    if (!mounted) return;
    applyState(() {
      _entries[index] = _ChatEntry(
        fromUser: false,
        text: entry.text,
        actions: outcomes,
        pending: const [],
        fallback: entry.fallback,
        usage: entry.usage,
      );
    });
    await _persist();
    _scrollBottom();
  }

  Future<void> undoImpl(int entryIndex, int actionIndex) async {
    final s = context.services;
    if (entryIndex < 0 || entryIndex >= _entries.length) return;
    final entry = _entries[entryIndex];
    if (actionIndex < 0 || actionIndex >= entry.actions.length) return;
    final action = entry.actions[actionIndex];
    final auditId = action.auditId;
    if (auditId == null || action.undone) return;
    final out = await s.aiAudit.rollback(auditId);
    if (!mounted) return;
    var undone = out.status == 'rolled_back';
    if (out.status == 'conflict' && out.restorableFields.isNotEmpty) {
      final chosen = await _pickFields(out.restorableFields);
      if (chosen == null || chosen.isEmpty) return;
      final partial = await s.aiAudit.rollback(auditId, fields: chosen);
      s.notifyChanged();
      _snack(partial.message);
      undone = partial.status == 'rolled_back' || partial.status == 'partial';
    } else {
      s.notifyChanged();
      _snack(out.message);
    }
    if (undone && mounted) {
      _markActionUndone(entryIndex, actionIndex);
      await _persist();
    }
  }

  void markActionUndoneImpl(int entryIndex, int actionIndex) {
    if (entryIndex < 0 || entryIndex >= _entries.length) return;
    final e = _entries[entryIndex];
    if (actionIndex < 0 || actionIndex >= e.actions.length) return;
    final actions = [...e.actions];
    actions[actionIndex] = actions[actionIndex].copyWith(undone: true);
    applyState(() {
      _entries[entryIndex] = _ChatEntry(
        fromUser: e.fromUser,
        text: e.text,
        actions: actions,
        pending: e.pending,
        fallback: e.fallback,
        usage: e.usage,
      );
    });
  }

  Future<List<String>?> pickFieldsImpl(List<String> restorable) {
    final chosen = <String>{...restorable};
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(AppStrings.of(context).tr('内容已被修改')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppStrings.of(context).tr('该内容在 AI 写入后已被修改，可选部分回滚或放弃。'), style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              for (final f in restorable)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: chosen.contains(f),
                  title: Text(f, style: const TextStyle(fontSize: 13)),
                  onChanged: (v) => setLocal(() => v == true ? chosen.add(f) : chosen.remove(f)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: Text(AppStrings.of(context).tr('放弃'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, chosen.toList()), child: Text(AppStrings.of(context).tr('部分回滚'))),
          ],
        ),
      ),
    );
  }

  void snackImpl(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

}
