import '../domain/ai_chat_models.dart';
import 'ai_client.dart';
import 'ai_cost_guard.dart';
import 'ai_usage_store.dart';
import 'ai_config_store.dart';
import 'ai_tool_executor.dart';
import 'category_suggester.dart';
import 'tools_registry.dart';
import '../../../core/app_strings.dart';
part 'ai_chat_service_actions.dart';
part 'ai_chat_service_transport.dart';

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

  Future<AiChatReply> send(String userText, {List<AiChatMessage> history = const []}) => AiChatServiceTransport(this).sendImpl(userText, history: history);
  Stream<AiChatStreamEvent> sendStream(String userText, {List<AiChatMessage> history = const [], AiCancelToken? cancelToken}) => AiChatServiceTransport(this).sendStreamImpl(userText, history: history, cancelToken: cancelToken);

  Future<AiChatReply> _finalizeResponse(AiModelResponse response, AiConfig config, String cacheKey) => AiChatServiceActions(this).finalizeResponseImpl(response, config, cacheKey);
  Future<List<AiActionOutcome>> executeActions(List<AiToolCall> calls) => AiChatServiceActions(this).executeActionsImpl(calls);
  Future<String?> _suggestion(Map<String, dynamic> args) => AiChatServiceActions(this).suggestionImpl(args);
  Future<String> _categoryHints(List<AiToolCall> calls) => AiChatServiceActions(this).categoryHintsImpl(calls);
  String _systemPrompt() => AiChatServiceActions(this).systemPromptImpl();
  String _contextMessage(List<ContextSnippet> snippets) => AiChatServiceActions(this).contextMessageImpl(snippets);
}
