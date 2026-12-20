import '../domain/ai_chat_models.dart';
import '../../../core/app_strings.dart';

class _CacheEntry {
  final AiModelResponse response;
  final DateTime at;
  _CacheEntry(this.response, this.at);
}

/// AI 成本防护（§6.4）：输入截断、每分钟请求限流、无副作用回复短缓存（只缓存 actions 为空的结果）。
class AiCostGuard {
  final int maxRequestsPerMinute;
  final int maxUserChars;
  final Duration cacheTtl;
  final DateTime Function() _now;

  final Map<int, DateTime> _requestTimes = {};
  final Map<String, _CacheEntry> _cache = {};
  int _seq = 0;
  int _cacheHits = 0;

  /// 本实例内的模型调用计数与 token 用量（累计值由 AiUsageStore 持久化）。
  int requests = 0;
  int promptTokens = 0;
  int completionTokens = 0;
  int totalTokens = 0;

  AiCostGuard({
    this.maxRequestsPerMinute = 20,
    this.maxUserChars = 1000,
    this.cacheTtl = const Duration(seconds: 60),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  int get cacheHits => _cacheHits;

  String sanitizeUserText(String text) {
    final t = text.trim();
    if (t.length <= maxUserChars) return t;
    return t.substring(0, maxUserChars);
  }

  /// 返回 null 表示允许本次请求；否则返回限流提示。
  String? checkRateLimit() {
    final now = _now();
    _requestTimes.removeWhere((_, t) => now.difference(t) > const Duration(minutes: 1));
    if (_requestTimes.length >= maxRequestsPerMinute) {
      return '${AppStrings.trData('AI 请求过于频繁，请稍后再试')}${AppStrings.trData('（每分钟最多 ')} $maxRequestsPerMinute ${AppStrings.trData(' 次）')}';
    }
    _requestTimes[_seq++] = now;
    return null;
  }

  AiModelResponse? cached(String key) {
    final e = _cache[key];
    if (e == null) return null;
    if (_now().difference(e.at) > cacheTtl) {
      _cache.remove(key);
      return null;
    }
    _cacheHits++;
    return e.response;
  }

  /// 记录一次模型响应（usage 可缺省，如某些后端不返回）。
  void recordResponse(AiUsage? usage) {
    requests++;
    if (usage == null) return;
    promptTokens += usage.promptTokens;
    completionTokens += usage.completionTokens;
    totalTokens += usage.totalTokens;
  }

  void putCache(String key, AiModelResponse response) {
    if (response.actions.isNotEmpty) return; // 有写操作的结果不缓存，避免重复执行
    if (_cache.length >= 100) _cache.remove(_cache.keys.first);
    _cache[key] = _CacheEntry(response, _now());
  }
}
