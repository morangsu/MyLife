class AiChatMessage {
  final String role; // system | user | assistant
  final String content;
  const AiChatMessage({required this.role, required this.content});

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

class AiToolCall {
  final String tool;
  final Map<String, dynamic> args;
  final int? targetId;
  const AiToolCall({required this.tool, required this.args, this.targetId});
}

class AiUsage {
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  const AiUsage({required this.promptTokens, required this.completionTokens, required this.totalTokens});
}

class AiModelResponse {
  final String reply;
  final List<AiToolCall> actions;
  final AiUsage? usage;
  const AiModelResponse({required this.reply, required this.actions, this.usage});
}

/// 本地检索上下文片段（由组合根注入，保持 ai_assist 不直接依赖 semantic data）。
class ContextSnippet {
  final String entityType;
  final String text;
  const ContextSnippet({required this.entityType, required this.text});
}

class AiActionOutcome {
  final String tool;
  final bool ok;
  final String message;
  final int? auditId;
  final String? entityType;
  final int? entityId;
  const AiActionOutcome({required this.tool, required this.ok, required this.message, this.auditId, this.entityType, this.entityId});
}

class AiChatReply {
  final String reply;
  final List<AiActionOutcome> actions;
  final bool fallback;

  /// 二次确认开启时：等待用户确认执行的动作（未执行）。
  final List<AiToolCall> pendingActions;

  const AiChatReply({
    required this.reply,
    required this.actions,
    required this.fallback,
    this.pendingActions = const [],
  });
}
