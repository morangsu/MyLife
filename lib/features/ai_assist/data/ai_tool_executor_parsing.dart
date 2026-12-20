part of 'ai_tool_executor.dart';

/// AI 工具执行器：参数解析与校验辅助（从主类拆出）。
int _requireInt(Map<String, dynamic> a, String key) {
  if (!a.containsKey(key)) throw AiToolViolation('${AppStrings.trData('缺少参数 ')}$key');
  return _asInt(a[key], key);
}

int? _optionalInt(Map<String, dynamic> a, String key) => a[key] == null ? null : _asInt(a[key], key);

/// 兼容真实模型输出：接受毫秒整数、数字字符串、ISO 日期或日期时间字符串（RFC3339）；其余拒绝。
DateTime? _parseOccurred(dynamic v) {
  if (v == null) return null;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  if (v is double && v == v.roundToDouble()) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  if (v is String) {
    final s = v.trim();
    if (s.isEmpty) return null;
    final ms = int.tryParse(s);
    if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso.isUtc ? iso.toLocal() : iso;
  }
  throw AiToolViolation(AppStrings.trData('occurred_at 必须为毫秒时间戳整数或 ISO 日期时间'));
}

int _asInt(dynamic v, String key) {
  if (v is int) return v;
  if (v is double && v == v.roundToDouble()) return v.toInt();
  throw AiToolViolation('$key${AppStrings.trData(' 必须为整数')}');
}

String _parseHealthDate(Object? v, Clock clock) {
  if (v == null || (v is String && v.trim().isEmpty)) return localDate(clock.now());
  final s = v.toString().trim();
  final parts = s.split('-');
  if (parts.length != 3) throw AiToolViolation(AppStrings.trData('local_date 必须为 YYYY-MM-DD'));
  final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) throw AiToolViolation(AppStrings.trData('local_date 必须为 YYYY-MM-DD'));
  final dt = DateTime(y, m, d);
  if (localDate(dt) != s) throw AiToolViolation(AppStrings.trData('local_date 非法'));
  return s;
}

double? _optionalDouble(Map<String, dynamic> a, String key) {
  final v = a[key];
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return null;
    final d = double.tryParse(t);
    if (d != null) return d;
  }
  throw AiToolViolation('$key${AppStrings.trData(' 必须为数字')}');
}

String? _optionalText(Object? v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

void _checkNonNegative(double? v, String key) {
  if (v != null && (v.isNaN || v.isInfinite || v < 0)) throw AiToolViolation('$key${AppStrings.trData(' 不能为负数')}');
}

List<String> _readTags(dynamic v) {
  if (v == null) return const [];
  if (v is List) {
    return [for (final e in v) e.toString().trim()].where((e) => e.isNotEmpty).toList();
  }
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return const [];
    try {
      final d = jsonDecode(t);
      if (d is List) return [for (final e in d) e.toString().trim()].where((e) => e.isNotEmpty).toList();
    } catch (_) {}
    return t.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }
  return const [];
}
