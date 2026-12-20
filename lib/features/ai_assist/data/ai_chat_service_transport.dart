part of 'ai_chat_service.dart';

/// AI 对话服务：同步发送与流式发送主流程（从主文件拆出）。
extension AiChatServiceTransport on AiChatService {
  Future<AiChatReply> sendImpl(String userText, {List<AiChatMessage> history = const []}) async {
    final text = costGuard.sanitizeUserText(userText);
    if (text.isEmpty) return const AiChatReply(reply: '', actions: [], fallback: false);
    final config = await store.loadConfig();
    if (!config.enabled) {
      return AiChatReply(
        reply: AppStrings.trData('AI 已关闭，可在“AI 设置”中开启。你仍可以继续使用本地记账、待办、日记等功能。'),
        actions: [],
        fallback: true,
      );
    }
    final apiKey = await store.loadApiKey();
    if (apiKey == null) {
      return AiChatReply(
        reply: AppStrings.trData('尚未配置 API Key，请到“AI 设置”填写（仅保存在本机安全存储）。'),
        actions: [],
        fallback: true,
      );
    }

    final limited = costGuard.checkRateLimit();
    if (limited != null) {
      return AiChatReply(reply: limited, actions: const [], fallback: true);
    }
    final cacheKey = '${config.model}\n$text';
    final cached = costGuard.cached(cacheKey);
    if (cached != null) {
      return AiChatReply(reply: cached.reply, actions: const [], fallback: false);
    }

    // 本地检索上下文（失败不影响对话）；日记可读范围开关（RFC-014）
    var snippets = const <ContextSnippet>[];
    final provider = contextProvider;
    if (provider != null) {
      try {
        snippets = await provider(text);
      } catch (_) {
        snippets = const [];
      }
    }
    if (!config.journalReadable) {
      snippets = snippets.where((s) => s.entityType != 'journal').toList();
    }
    if (!config.healthReadable) {
      snippets = snippets.where((s) => s.entityType != 'diet' && s.entityType != 'exercise').toList();
    }

    final messages = <AiChatMessage>[
      AiChatMessage(role: 'system', content: _systemPrompt()),
      ...(history.length > 8 ? history.sublist(history.length - 8) : history),
      if (snippets.isNotEmpty) AiChatMessage(role: 'user', content: _contextMessage(snippets)),
      AiChatMessage(role: 'user', content: text),
    ];

    final client = clientFactory(config, apiKey);
    AiModelResponse? response;
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final attemptMessages = attempt == 0
            ? messages
            : [
                ...messages,
                const AiChatMessage(
                  role: 'user',
                  content: '请只输出符合约定 JSON schema 的合法 JSON（{"reply": "...", "actions": [...]}）。',
                ),
              ];
        response = await client.complete(messages: attemptMessages);
        break;
      } on AiClientException catch (e) {
        lastError = e;
        if (!e.retryable) break;
      } catch (e) {
        lastError = e;
        break;
      }
    }
    if (response == null) {
      return AiChatReply(
        reply: '${AppStrings.trData('AI 调用失败：')}$lastError${AppStrings.trData('。可稍后重试，或继续使用本地功能。')}',
        actions: const [],
        fallback: true,
      );
    }

    return _finalizeResponse(response, config, cacheKey);
  }

  Stream<AiChatStreamEvent> sendStreamImpl(
    String userText, {
    List<AiChatMessage> history = const [],
    AiCancelToken? cancelToken,
  }) async* {
    final text = costGuard.sanitizeUserText(userText);
    if (text.isEmpty) {
      yield const AiChatStreamDone(AiChatReply(reply: '', actions: [], fallback: false));
      return;
    }
    final config = await store.loadConfig();
    if (!config.enabled) {
      yield AiChatStreamDone(AiChatReply(
        reply: AppStrings.trData('AI 已关闭，可在“AI 设置”中开启。你仍可以继续使用本地记账、待办、日记等功能。'),
        actions: [],
        fallback: true,
      ));
      return;
    }
    final apiKey = await store.loadApiKey();
    if (apiKey == null) {
      yield AiChatStreamDone(AiChatReply(
        reply: AppStrings.trData('尚未配置 API Key，请到“AI 设置”填写（仅保存在本机安全存储）。'),
        actions: [],
        fallback: true,
      ));
      return;
    }
    final limited = costGuard.checkRateLimit();
    if (limited != null) {
      yield AiChatStreamDone(AiChatReply(reply: limited, actions: const [], fallback: true));
      return;
    }
    final cacheKey = config.model + '\n' + text;
    final cached = costGuard.cached(cacheKey);
    if (cached != null) {
      yield AiChatStreamDone(AiChatReply(reply: cached.reply, actions: const [], fallback: false));
      return;
    }
    var snippets = const <ContextSnippet>[];
    final provider = contextProvider;
    if (provider != null) {
      try {
        snippets = await provider(text);
      } catch (_) {
        snippets = const [];
      }
    }
    if (!config.journalReadable) {
      snippets = snippets.where((s) => s.entityType != 'journal').toList();
    }
    if (!config.healthReadable) {
      snippets = snippets.where((s) => s.entityType != 'diet' && s.entityType != 'exercise').toList();
    }
    final messages = <AiChatMessage>[
      AiChatMessage(role: 'system', content: _systemPrompt()),
      ...(history.length > 8 ? history.sublist(history.length - 8) : history),
      if (snippets.isNotEmpty) AiChatMessage(role: 'user', content: _contextMessage(snippets)),
      AiChatMessage(role: 'user', content: text),
    ];
    final client = clientFactory(config, apiKey);
    AiModelResponse? response;
    Object? lastError;
    var emittedText = '';
    for (var attempt = 0; attempt < 2; attempt++) {
      if (cancelToken?.isCancelled == true) {
        yield AiChatStreamCancelled(partialText: emittedText);
        return;
      }
      final attemptMessages = attempt == 0
          ? messages
          : [
              ...messages,
              const AiChatMessage(
                role: 'user',
                content: '请只输出符合约定 JSON schema 的合法 JSON（{"reply": "...", "actions": [...]}）。',
              ),
            ];
      try {
        if (client is StreamingAiClient) {
          final buffer = StringBuffer();
          AiUsage? usage;
          var attemptText = '';
          await for (final delta in client.stream(messages: attemptMessages, cancelToken: cancelToken)) {
            if (cancelToken?.isCancelled == true) {
              yield AiChatStreamCancelled(partialText: emittedText);
              return;
            }
            final content = delta.content;
            if (content != null && content.isNotEmpty) {
              buffer.write(content);
              final partial = extractPartialReplyText(buffer.toString());
              if (partial != null && partial.length > attemptText.length) {
                final inc = partial.substring(attemptText.length);
                attemptText = partial;
                emittedText += inc;
                yield AiChatStreamDelta(inc);
              }
            }
            if (delta.usage != null) usage = delta.usage;
          }
          if (cancelToken?.isCancelled == true) {
            yield AiChatStreamCancelled(partialText: emittedText);
            return;
          }
          if (buffer.isEmpty) throw AiClientException(AppStrings.trData('响应缺少 content'));
          response = OpenAiCompatibleClient.parseModelContent(buffer.toString(), usage: usage);
          break;
        } else {
          response = await client.complete(messages: attemptMessages);
          break;
        }
      } on AiCancelledException {
        yield AiChatStreamCancelled(partialText: emittedText);
        return;
      } on AiClientException catch (e) {
        lastError = e;
        if (!e.retryable || emittedText.isNotEmpty) break;
      } catch (e) {
        lastError = e;
        break;
      }
    }
    if (response == null) {
      yield AiChatStreamDone(AiChatReply(
        reply: '${AppStrings.trData('AI 调用失败：')}$lastError${AppStrings.trData('。可稍后重试，或继续使用本地功能。')}',
        actions: const [],
        fallback: true,
      ));
      return;
    }
    if (client is! StreamingAiClient && response.reply.isNotEmpty) {
      emittedText = response.reply;
      yield AiChatStreamDelta(response.reply);
    }
    if (cancelToken?.isCancelled == true) {
      yield AiChatStreamCancelled(partialText: emittedText);
      return;
    }
    final reply = await _finalizeResponse(response, config, cacheKey);
    yield AiChatStreamDone(reply);
  }
}
