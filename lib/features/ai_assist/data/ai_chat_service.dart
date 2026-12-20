import '../domain/ai_chat_models.dart';
import 'ai_client.dart';
import 'ai_cost_guard.dart';
import 'ai_usage_store.dart';
import 'ai_config_store.dart';
import 'ai_tool_executor.dart';
import 'category_suggester.dart';
import 'tools_registry.dart';
part 'ai_chat_service_actions.dart';

typedef AiClientFactory = AiClient Function(AiConfig config, String apiKey);
typedef AiContextProvider = Future<List<ContextSnippet>> Function(String query);

/// AI 对话服务（M2）：组装上下文 → 调用云端模型（JSON schema）→ 逐条校验并执行工具（白名单/审计）。
/// 红线：只执行 aiToolRegistry 里的写工具；未注册/只读/删除/权限类动作一律拒绝并告知用户。
class AiChatService {
  final AiToolExecutor executor;
  final AiConfigStore store;
  final AiClientFactory clientFactory;
  final AiContextProvider? contextProvider;
  final AiCostGuard costGuard;
  final AiUsageStore? usageStore;
  final CategorySuggester? categorySuggester;

  AiChatService({
    required this.executor,
    required this.store,
    required this.clientFactory,
    this.contextProvider,
    this.usageStore,
    this.categorySuggester,
    AiCostGuard? costGuard,
  }) : costGuard = costGuard ?? AiCostGuard();

  Future<AiChatReply> send(String userText, {List<AiChatMessage> history = const []}) async {
    final text = costGuard.sanitizeUserText(userText);
    if (text.isEmpty) return const AiChatReply(reply: '', actions: [], fallback: false);
    final config = await store.loadConfig();
    if (!config.enabled) {
      return const AiChatReply(
        reply: 'AI 已关闭，可在“AI 设置”中开启。你仍可以继续使用本地记账、待办、日记等功能。',
        actions: [],
        fallback: true,
      );
    }
    final apiKey = await store.loadApiKey();
    if (apiKey == null) {
      return const AiChatReply(
        reply: '尚未配置 API Key，请到“AI 设置”填写（仅保存在本机安全存储）。',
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
        reply: 'AI 调用失败：$lastError。可稍后重试，或继续使用本地功能。',
        actions: const [],
        fallback: true,
      );
    }

    return _finalizeResponse(response, config, cacheKey);
  }

  Stream<AiChatStreamEvent> sendStream(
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
      yield const AiChatStreamDone(AiChatReply(
        reply: 'AI 已关闭，可在“AI 设置”中开启。你仍可以继续使用本地记账、待办、日记等功能。',
        actions: [],
        fallback: true,
      ));
      return;
    }
    final apiKey = await store.loadApiKey();
    if (apiKey == null) {
      yield const AiChatStreamDone(AiChatReply(
        reply: '尚未配置 API Key，请到“AI 设置”填写（仅保存在本机安全存储）。',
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
          if (buffer.isEmpty) throw const AiClientException('响应缺少 content');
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
        reply: 'AI 调用失败：$lastError。可稍后重试，或继续使用本地功能。',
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

  Future<AiChatReply> _finalizeResponse(AiModelResponse response, AiConfig config, String cacheKey) => AiChatServiceActions(this).finalizeResponseImpl(response, config, cacheKey);
  Future<List<AiActionOutcome>> executeActions(List<AiToolCall> calls) => AiChatServiceActions(this).executeActionsImpl(calls);
  Future<String?> _suggestion(Map<String, dynamic> args) => AiChatServiceActions(this).suggestionImpl(args);
  Future<String> _categoryHints(List<AiToolCall> calls) => AiChatServiceActions(this).categoryHintsImpl(calls);
  String _systemPrompt() => AiChatServiceActions(this).systemPromptImpl();
  String _contextMessage(List<ContextSnippet> snippets) => AiChatServiceActions(this).contextMessageImpl(snippets);
}
