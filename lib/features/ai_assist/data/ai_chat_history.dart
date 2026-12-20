import 'dart:convert';

import 'ai_config_store.dart';

class AiChatHistoryEntry {
  final bool fromUser;
  final String text;
  const AiChatHistoryEntry({required this.fromUser, required this.text});

  Map<String, dynamic> toJson() => {'fromUser': fromUser, 'text': text};

  factory AiChatHistoryEntry.fromJson(Map<String, dynamic> j) =>
      AiChatHistoryEntry(fromUser: j['fromUser'] == true, text: j['text']?.toString() ?? '');
}

/// AI 对话历史持久化（仅文本，保存最近 [maxEntries] 条；可清空）。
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
