import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/security/url_safety.dart';
import '../domain/ai_chat_models.dart';

class AiClientException implements Exception {
  final String message;
  final bool retryable;
  const AiClientException(this.message, {this.retryable = true});
  @override
  String toString() => message;
}

/// AI 客户端抽象（RFC-029：可替换为任意 OpenAI 兼容后端，domain/presentation 不动）。
abstract class AiClient {
  Future<AiModelResponse> complete({required List<AiChatMessage> messages});
}

/// OpenAI 兼容 Chat Completions 客户端（默认指向 DeepSeek，境内可达）。
class OpenAiCompatibleClient implements AiClient {
  final String baseUrl;
  final String apiKey;
  final String model;
  final http.Client? httpClient;
  final Duration timeout;

  OpenAiCompatibleClient({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.httpClient,
    this.timeout = const Duration(seconds: 30),
  });

  Uri get _endpoint {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) return Uri.parse(trimmed);
    return Uri.parse('$trimmed/chat/completions');
  }

  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async {
    if (!isTlsOrLoopbackUrl(baseUrl)) {
      throw const AiClientException('Base URL 必须使用 HTTPS（仅 localhost / 127.0.0.1 允许 HTTP）', retryable: false);
    }
    final client = httpClient ?? http.Client();
    try {
      final resp = await client
          .post(
            _endpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': model,
              'messages': [for (final m in messages) m.toJson()],
              'temperature': 0.2,
              'response_format': {'type': 'json_object'},
              'stream': false,
            }),
          )
          .timeout(timeout);
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw const AiClientException('鉴权失败：API Key 无效或无权限', retryable: false);
      }
      if (resp.statusCode == 429) {
        throw const AiClientException('请求过于频繁或额度不足，请稍后重试', retryable: false);
      }
      if (resp.statusCode >= 500) {
        throw AiClientException('AI 服务暂时不可用（HTTP ${resp.statusCode}）', retryable: false);
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw AiClientException('请求失败（HTTP ${resp.statusCode}）', retryable: false);
      }
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      String? content;
      if (decoded is Map) {
        final choices = decoded['choices'];
        if (choices is List && choices.isNotEmpty) {
          final first = choices.first;
          if (first is Map) {
            final message = first['message'];
            if (message is Map) {
              final c = message['content'];
              if (c is String) content = c;
            }
          }
        }
      }
      if (content == null) throw const AiClientException('响应缺少 content');
      AiUsage? usage;
      if (decoded is Map) {
        final u = decoded['usage'];
        if (u is Map) {
          final p = u['prompt_tokens'];
          final c = u['completion_tokens'];
          final total = u['total_tokens'];
          final pt = p is num ? p.toInt() : 0;
          final ct = c is num ? c.toInt() : 0;
          final tt = total is num ? total.toInt() : pt + ct;
          if (p is num || c is num || total is num) {
            usage = AiUsage(promptTokens: pt, completionTokens: ct, totalTokens: tt);
          }
        }
      }
      return parseModelContent(content, usage: usage);
    } on AiClientException {
      rethrow;
    } on TimeoutException {
      throw const AiClientException('请求超时，请检查网络后重试', retryable: false);
    } on http.ClientException catch (e) {
      throw AiClientException('网络连接失败：${e.message}', retryable: false);
    } catch (e) {
      throw AiClientException('网络或解析失败：$e', retryable: false);
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// 解析模型输出：仅接受 {"reply": "...", "actions": [...]}；不合法抛 AiClientException。
  static AiModelResponse parseModelContent(String content, {AiUsage? usage}) {
    Map<String, dynamic> map;
    try {
      var text = content.trim();
      if (text.startsWith('\x60\x60\x60')) {
        text = text.replaceAll(RegExp(r'^\x60\x60\x60(?:json)?\s*|\s*\x60\x60\x60$'), '');
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map) throw const FormatException();
      map = decoded.cast<String, dynamic>();
    } catch (_) {
      throw const AiClientException('AI 输出不是合法 JSON');
    }
    final reply = map['reply'];
    final actions = <AiToolCall>[];
    final rawActions = map['actions'];
    if (rawActions is List) {
      for (final a in rawActions) {
        if (a is! Map) continue;
        final tool = a['tool'];
        if (tool is! String || tool.isEmpty) continue;
        final argsRaw = a['args'];
        final args = argsRaw is Map ? argsRaw.cast<String, dynamic>() : <String, dynamic>{};
        final tid = a['target_id'];
        int? targetId;
        if (tid is int) {
          targetId = tid;
        } else if (tid is double && tid == tid.roundToDouble()) {
          targetId = tid.toInt();
        }
        actions.add(AiToolCall(tool: tool, args: args, targetId: targetId));
      }
    }
    return AiModelResponse(reply: reply is String ? reply : '', actions: actions, usage: usage);
  }
}
