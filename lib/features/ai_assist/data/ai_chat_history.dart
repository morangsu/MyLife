import 'dart:convert';

import '../domain/ai_chat_models.dart';
import 'ai_config_store.dart';

class AiChatHistoryEntry {
  final bool fromUser;
  final String text;
  final List<AiActionOutcome> actions;
  final List<AiToolCall> pending;
  final bool fallback;
  final AiUsage? usage;

  const AiChatHistoryEntry({
    required this.fromUser,
    required this.text,
    this.actions = const [],
    this.pending = const [],
    this.fallback = false,
    this.usage,
  });

  Map<String, dynamic> toJson() => {
        'fromUser': fromUser,
        'text': text,
        if (actions.isNotEmpty) 'actions': [for (final a in actions) a.toJson()],
        if (pending.isNotEmpty) 'pending': [for (final p in pending) p.toJson()],
        if (fallback) 'fallback': true,
        if (usage != null) 'usage': usage!.toJson(),
      };

  factory AiChatHistoryEntry.fromJson(Map<String, dynamic> j) {
    final actions = <AiActionOutcome>[];
    final rawActions = j['actions'];
    if (rawActions is List) {
      for (final a in rawActions) {
        if (a is Map) {
          try {
            actions.add(AiActionOutcome.fromJson(a.cast<String, dynamic>()));
          } catch (_) {}
        }
      }
    }
    final pending = <AiToolCall>[];
    final rawPending = j['pending'];
    if (rawPending is List) {
      for (final p in rawPending) {
        if (p is Map) {
          try {
            pending.add(AiToolCall.fromJson(p.cast<String, dynamic>()));
          } catch (_) {}
        }
      }
    }
    AiUsage? usage;
    final rawUsage = j['usage'];
    if (rawUsage is Map) {
      try {
        usage = AiUsage.fromJson(rawUsage.cast<String, dynamic>());
      } catch (_) {}
    }
    return AiChatHistoryEntry(
      fromUser: j['fromUser'] == true,
      text: j['text']?.toString() ?? '',
      actions: actions,
      pending: pending,
      fallback: j['fallback'] == true,
      usage: usage,
    );
  }
}

/// AI 对话历史持久化（最近 [maxEntries] 条；可清空）。
/// 保存文本、工具动作结果（含审计 id 与已撤销标记）、待确认动作及 token 用量；
/// 撤销操作仍以数据库中的 AI 审计日志与业务记录为准。
class AiChatHistoryStore {
  static const String key = 'mylife.ai.history';
  final KeyValueStore store;
  final int maxEntries;

  AiChatHistoryStore(this.store, {this.maxEntries = 100});

  Future<List<AiChatHistoryEntry>> load() async {
    final raw = await store.read(key);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final e in decoded)
          if (e is Map) AiChatHistoryEntry.fromJson(e.cast<String, dynamic>()),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<AiChatHistoryEntry> entries) {
    final trimmed = entries.length > maxEntries ? entries.sublist(entries.length - maxEntries) : entries;
    return store.write(key, jsonEncode([for (final e in trimmed) e.toJson()]));
  }

  Future<void> clear() => store.delete(key);
}
