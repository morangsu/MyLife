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

/// 支持 SSE 流式返回的客户端（失败/取消时抛出 AiClientException / AiCancelledException）。
abstract class StreamingAiClient implements AiClient {
  Stream<AiStreamDelta> stream({required List<AiChatMessage> messages, AiCancelToken? cancelToken});
}

/// OpenAI 兼容 Chat Completions 客户端（默认指向 DeepSeek，境内可达）。
class OpenAiCompatibleClient implements StreamingAiClient {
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

  @override
  Stream<AiStreamDelta> stream({required List<AiChatMessage> messages, AiCancelToken? cancelToken}) async* {
    if (!isTlsOrLoopbackUrl(baseUrl)) {
      throw const AiClientException('Base URL 必须使用 HTTPS（仅 localhost / 127.0.0.1 允许 HTTP）', retryable: false);
    }
    if (cancelToken?.isCancelled == true) throw const AiCancelledException();
    final client = httpClient ?? http.Client();
    cancelToken?.onCancel = () {
      if (httpClient == null) {
        try {
          client.close();
        } catch (_) {}
      }
    };
    try {
      final req = http.Request('POST', _endpoint)
        ..headers.addAll({
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
          'Accept': 'text/event-stream',
        })
        ..body = jsonEncode({
          'model': model,
          'messages': [for (final m in messages) m.toJson()],
          'temperature': 0.2,
          'response_format': {'type': 'json_object'},
          'stream': true,
          'stream_options': {'include_usage': true},
        });
      final resp = await client.send(req).timeout(timeout);
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw const AiClientException('鉴权失败：API Key 无效或无权限', retryable: false);
      }
      if (resp.statusCode == 429) {
        throw const AiClientException('请求过于频繁或额度不足，请稍后重试', retryable: false);
      }
      if (resp.statusCode >= 500) {
        throw AiClientException('AI 服务暂时不可用（HTTP ' + resp.statusCode.toString() + '）', retryable: false);
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw AiClientException('请求失败（HTTP ' + resp.statusCode.toString() + '）', retryable: false);
      }
      final contentType = resp.headers['content-type'] ?? '';
      if (!contentType.contains('text/event-stream')) {
        final body = await resp.stream.bytesToString();
        if (cancelToken?.isCancelled == true) throw const AiCancelledException();
        final decoded = jsonDecode(body);
        String? content;
        AiUsage? usage;
        if (decoded is Map) {
          usage = _usageFrom(decoded['usage']);
          final choices = decoded['choices'];
          if (choices is List && choices.isNotEmpty && choices.first is Map) {
            final message = (choices.first as Map)['message'];
            if (message is Map && message['content'] is String) content = message['content'] as String;
          }
        }
        if (content != null) yield AiStreamDelta(content: content, usage: usage);
        return;
      }
      await for (final line in resp.stream.transform(utf8.decoder).transform(const LineSplitter())) {
        if (cancelToken?.isCancelled == true) throw const AiCancelledException();
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;
        final data = trimmed.substring(5).trim();
        if (data.isEmpty) continue;
        if (data == '[DONE]') break;
        Map<String, dynamic>? chunk;
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map) chunk = decoded.cast<String, dynamic>();
        } catch (_) {
          continue;
        }
        if (chunk == null) continue;
        final choices = chunk['choices'];
        if (choices is List && choices.isNotEmpty && choices.first is Map) {
          final delta = (choices.first as Map)['delta'];
          if (delta is Map) {
            final content = delta['content'];
            if (content is String && content.isNotEmpty) yield AiStreamDelta(content: content);
          }
        }
        final usage = _usageFrom(chunk['usage']);
        if (usage != null) yield AiStreamDelta(usage: usage);
      }
      if (cancelToken?.isCancelled == true) throw const AiCancelledException();
    } on AiCancelledException {
      rethrow;
    } on AiClientException {
      rethrow;
    } on TimeoutException {
      throw const AiClientException('请求超时，请检查网络后重试', retryable: false);
    } on http.ClientException catch (e) {
      if (cancelToken?.isCancelled == true) throw const AiCancelledException();
      throw AiClientException('网络连接失败：' + e.message, retryable: false);
    } catch (e) {
      if (cancelToken?.isCancelled == true) throw const AiCancelledException();
      throw AiClientException('网络或解析失败：' + e.toString(), retryable: false);
    } finally {
      if (cancelToken != null) cancelToken.onCancel = null;
      if (httpClient == null) client.close();
    }
  }

  static AiUsage? _usageFrom(Object? raw) {
    if (raw is! Map) return null;
    final p = raw['prompt_tokens'];
    final c = raw['completion_tokens'];
    final total = raw['total_tokens'];
    if (p is! num && c is! num && total is! num) return null;
    final pt = p is num ? p.toInt() : 0;
    final ct = c is num ? c.toInt() : 0;
    final tt = total is num ? total.toInt() : pt + ct;
    return AiUsage(promptTokens: pt, completionTokens: ct, totalTokens: tt);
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


/// 从流式累积的原始 JSON 中尽力提取 reply 字符串（支持未闭合字符串与常见转义）。
/// 模型未按 JSON 输出时返回原始文本前缀；尚无可用文本返回 null。
String? extractPartialReplyText(String raw) {
  var s = raw.trimLeft();
  if (s.isEmpty) return null;
  if (s.length >= 3 && s.codeUnitAt(0) == 0x60 && s.codeUnitAt(1) == 0x60 && s.codeUnitAt(2) == 0x60) {
    final nl = s.indexOf('\n');
    if (nl < 0) return null;
    s = s.substring(nl + 1);
  }
  if (!s.startsWith('{')) return s;
  const key = '"reply"';
  final k = s.indexOf(key);
  if (k < 0) return null;
  var i = k + key.length;
  bool isWs(int cu) => cu == 0x20 || cu == 0x0a || cu == 0x0d || cu == 0x09;
  while (i < s.length && isWs(s.codeUnitAt(i))) {
    i++;
  }
  if (i >= s.length || s.codeUnitAt(i) != 0x3a) return null;
  i++;
  while (i < s.length && isWs(s.codeUnitAt(i))) {
    i++;
  }
  if (i >= s.length || s.codeUnitAt(i) != 0x22) return null;
  i++;
  final out = StringBuffer();
  while (i < s.length) {
    final cu = s.codeUnitAt(i);
    if (cu == 0x5c) {
      if (i + 1 >= s.length) break;
      final n = s.codeUnitAt(i + 1);
      if (n == 0x22) {
        out.writeCharCode(0x22);
        i += 2;
      } else if (n == 0x5c) {
        out.writeCharCode(0x5c);
        i += 2;
      } else if (n == 0x2f) {
        out.writeCharCode(0x2f);
        i += 2;
      } else if (n == 0x6e) {
        out.writeCharCode(0x0a);
        i += 2;
      } else if (n == 0x72) {
        out.writeCharCode(0x0d);
        i += 2;
      } else if (n == 0x74) {
        out.writeCharCode(0x09);
        i += 2;
      } else if (n == 0x62) {
        out.writeCharCode(0x08);
        i += 2;
      } else if (n == 0x66) {
        out.writeCharCode(0x0c);
        i += 2;
      } else if (n == 0x75) {
        if (i + 6 > s.length) return out.toString();
        final code = int.tryParse(s.substring(i + 2, i + 6), radix: 16);
        if (code == null) return out.toString();
        out.writeCharCode(code);
        i += 6;
      } else {
        return out.toString();
      }
    } else if (cu == 0x22) {
      return out.toString();
    } else {
      out.writeCharCode(cu);
      i++;
    }
  }
  return out.toString();
}
