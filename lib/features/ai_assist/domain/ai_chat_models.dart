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

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'args': args,
        if (targetId != null) 'target_id': targetId,
      };

  factory AiToolCall.fromJson(Map<String, dynamic> j) {
    final argsRaw = j['args'];
    final tid = j['target_id'];
    int? targetId;
    if (tid is int) {
      targetId = tid;
    } else if (tid is num && tid == tid.roundToDouble()) {
      targetId = tid.toInt();
    }
    return AiToolCall(
      tool: j['tool']?.toString() ?? '',
      args: argsRaw is Map ? argsRaw.cast<String, dynamic>() : <String, dynamic>{},
      targetId: targetId,
    );
  }
}

class AiUsage {
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  const AiUsage({required this.promptTokens, required this.completionTokens, required this.totalTokens});

  Map<String, dynamic> toJson() => {
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'total_tokens': totalTokens,
      };

  factory AiUsage.fromJson(Map<String, dynamic> j) => AiUsage(
        promptTokens: (j['prompt_tokens'] as num?)?.toInt() ?? 0,
        completionTokens: (j['completion_tokens'] as num?)?.toInt() ?? 0,
        totalTokens: (j['total_tokens'] as num?)?.toInt() ?? 0,
      );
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

  /// 已通过审计回滚（或部分回滚）；持久化后重启仍不再显示撤销按钮。
  final bool undone;
  const AiActionOutcome({
    required this.tool,
    required this.ok,
    required this.message,
    this.auditId,
    this.entityType,
    this.entityId,
    this.undone = false,
  });

  AiActionOutcome copyWith({bool? undone}) => AiActionOutcome(
        tool: tool,
        ok: ok,
        message: message,
        auditId: auditId,
        entityType: entityType,
        entityId: entityId,
        undone: undone ?? this.undone,
      );

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'ok': ok,
        'message': message,
        if (auditId != null) 'audit_id': auditId,
        if (entityType != null) 'entity_type': entityType,
        if (entityId != null) 'entity_id': entityId,
        if (undone) 'undone': true,
      };

  factory AiActionOutcome.fromJson(Map<String, dynamic> j) => AiActionOutcome(
        tool: j['tool']?.toString() ?? '',
        ok: j['ok'] == true,
        message: j['message']?.toString() ?? '',
        auditId: (j['audit_id'] as num?)?.toInt(),
        entityType: j['entity_type']?.toString(),
        entityId: (j['entity_id'] as num?)?.toInt(),
        undone: j['undone'] == true,
      );
}

class AiChatReply {
  final String reply;
  final List<AiActionOutcome> actions;
  final bool fallback;

  /// 二次确认开启时：等待用户确认执行的动作（未执行）。
  final List<AiToolCall> pendingActions;

  /// 本次调用的 token 用量（缓存/无 usage 时为 null）。
  final AiUsage? usage;

  const AiChatReply({
    required this.reply,
    required this.actions,
    required this.fallback,
    this.pendingActions = const [],
    this.usage,
  });
}

/// 客户端层流式片段：content 与 usage 可分别出现（OpenAI 流式 usage 在末尾）。
class AiStreamDelta {
  final String? content;
  final AiUsage? usage;
  const AiStreamDelta({this.content, this.usage});
}

class AiCancelledException implements Exception {
  const AiCancelledException();
  @override
  String toString() => '已取消请求';
}

/// 可取消的请求令牌；cancel() 触发 onCancel（用于关闭 HTTP 客户端）。
class AiCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final cb = _onCancel;
    _onCancel = null;
    cb?.call();
  }

  set onCancel(void Function()? cb) {
    if (_cancelled) {
      cb?.call();
    } else {
      _onCancel = cb;
    }
  }
}

sealed class AiChatStreamEvent {
  const AiChatStreamEvent();
}

class AiChatStreamDelta extends AiChatStreamEvent {
  final String text;
  const AiChatStreamDelta(this.text);
}

class AiChatStreamDone extends AiChatStreamEvent {
  final AiChatReply reply;
  const AiChatStreamDone(this.reply);
}

class AiChatStreamCancelled extends AiChatStreamEvent {
  final String partialText;
  const AiChatStreamCancelled({this.partialText = ''});
}
