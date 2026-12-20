import 'dart:convert';

import '../domain/ai_chat_models.dart';
import 'ai_config_store.dart';

class AiUsageTotals {
  final int requests;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;

  const AiUsageTotals({
    this.requests = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
  });

  Map<String, dynamic> toJson() => {
        'requests': requests,
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'total_tokens': totalTokens,
      };

  factory AiUsageTotals.fromJson(Map<String, dynamic> j) => AiUsageTotals(
        requests: (j['requests'] as num?)?.toInt() ?? 0,
        promptTokens: (j['prompt_tokens'] as num?)?.toInt() ?? 0,
        completionTokens: (j['completion_tokens'] as num?)?.toInt() ?? 0,
        totalTokens: (j['total_tokens'] as num?)?.toInt() ?? 0,
      );

  AiUsageTotals add(AiUsage? usage) => AiUsageTotals(
        requests: requests + 1,
        promptTokens: promptTokens + (usage?.promptTokens ?? 0),
        completionTokens: completionTokens + (usage?.completionTokens ?? 0),
        totalTokens: totalTokens + (usage?.totalTokens ?? 0),
      );
}

/// AI 用量统计持久化（仅计数，不估算费用/金额）。
class AiUsageStore {
  static const String key = 'mylife.ai.usage';
  final KeyValueStore store;
  AiUsageStore(this.store);

  Future<AiUsageTotals> load() async {
    final raw = await store.read(key);
    if (raw == null || raw.trim().isEmpty) return const AiUsageTotals();
    try {
      final d = jsonDecode(raw);
      if (d is Map) return AiUsageTotals.fromJson(d.cast<String, dynamic>());
    } catch (_) {}
    return const AiUsageTotals();
  }

  Future<AiUsageTotals> add(AiUsage? usage) async {
    final next = (await load()).add(usage);
    await store.write(key, jsonEncode(next.toJson()));
    return next;
  }

  Future<void> clear() => store.delete(key);
}
