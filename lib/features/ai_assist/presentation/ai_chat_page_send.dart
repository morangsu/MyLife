part of 'ai_chat_page.dart';

/// AI 对话页：发送主流程（从 actions 拆出）。
extension AiChatPageSendActions on _AiChatPageState {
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
}
