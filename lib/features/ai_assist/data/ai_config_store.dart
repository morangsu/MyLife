import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AiConfig {
  final bool enabled;
  final String baseUrl;
  final String model;
  final bool journalReadable;
  final bool healthReadable;

  /// 费用估算单价（元 / 百万 tokens；仅本地估算，可按服务商账单修改）。
  final double inputPricePerMillion;
  final double outputPricePerMillion;

  /// RFC-014：AI 写操作二次确认开关（默认关，开启后 AI 的写操作先展示、用户点确认才执行）。
  final bool confirmWrites;

  const AiConfig({
    this.enabled = true,
    this.baseUrl = 'https://api.deepseek.com',
    this.model = 'deepseek-chat',
    this.journalReadable = true,
    this.healthReadable = true,
    this.inputPricePerMillion = 2.0,
    this.outputPricePerMillion = 3.0,
    this.confirmWrites = false,
  });

  AiConfig copyWith({bool? enabled, String? baseUrl, String? model, bool? journalReadable, bool? healthReadable, double? inputPricePerMillion, double? outputPricePerMillion, bool? confirmWrites}) => AiConfig(
        enabled: enabled ?? this.enabled,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        journalReadable: journalReadable ?? this.journalReadable,
        healthReadable: healthReadable ?? this.healthReadable,
        inputPricePerMillion: inputPricePerMillion ?? this.inputPricePerMillion,
        outputPricePerMillion: outputPricePerMillion ?? this.outputPricePerMillion,
        confirmWrites: confirmWrites ?? this.confirmWrites,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'baseUrl': baseUrl,
        'model': model,
        'journalReadable': journalReadable,
        'healthReadable': healthReadable,
        'inputPricePerMillion': inputPricePerMillion,
        'outputPricePerMillion': outputPricePerMillion,
        'confirmWrites': confirmWrites,
      };

  factory AiConfig.fromJson(Map<String, dynamic> j) => AiConfig(
        enabled: j['enabled'] != false,
        baseUrl: (j['baseUrl'] is String && (j['baseUrl'] as String).trim().isNotEmpty)
            ? (j['baseUrl'] as String).trim()
            : 'https://api.deepseek.com',
        model: (j['model'] is String && (j['model'] as String).trim().isNotEmpty)
            ? (j['model'] as String).trim()
            : 'deepseek-chat',
        journalReadable: j['journalReadable'] != false,
        healthReadable: j['healthReadable'] != false,
        inputPricePerMillion: _price(j['inputPricePerMillion'], 2.0),
        outputPricePerMillion: _price(j['outputPricePerMillion'], 3.0),
        confirmWrites: j['confirmWrites'] == true,
      );

  static double _price(Object? raw, double fallback) {
    final v = raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '');
    if (v == null || v.isNaN || v.isInfinite || v < 0) return fallback;
    return v;
  }
}

abstract class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

/// 生产环境：API Key 与 AI 配置保存在系统安全存储（Keystore/Keychain）。
class SecureKeyValueStore implements KeyValueStore {
  final FlutterSecureStorage _storage;
  SecureKeyValueStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class AiConfigStore {
  static const String configKey = 'mylife.ai.config';
  static const String apiKeyKey = 'mylife.ai.apiKey';

  final KeyValueStore store;
  AiConfigStore(this.store);

  Future<AiConfig> loadConfig() async {
    final raw = await store.read(configKey);
    if (raw == null) return const AiConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return AiConfig.fromJson(decoded.cast<String, dynamic>());
      return const AiConfig();
    } catch (_) {
      return const AiConfig();
    }
  }

  Future<void> saveConfig(AiConfig config) => store.write(configKey, jsonEncode(config.toJson()));

  Future<String?> loadApiKey() async {
    final v = await store.read(apiKeyKey);
    return v == null || v.trim().isEmpty ? null : v;
  }

  Future<void> saveApiKey(String key) {
    final t = key.trim();
    if (t.isEmpty) return store.delete(apiKeyKey);
    return store.write(apiKeyKey, t);
  }

  Future<bool> hasApiKey() async => (await loadApiKey()) != null;
}
